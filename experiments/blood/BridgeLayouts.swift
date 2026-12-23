import CoreGraphics

// Reuse the phase 2 Blood topology computation. No Swift model decisions
// are fed back into the experimental layouts.
struct Snapshot {
  let topology: SpaceTopology
  let keys: [TilingLayoutID]
  private let tokens: [String: UInt32]

  func token(_ display: String?) -> UInt32 {
    display.flatMap { tokens[$0] } ?? 0
  }
  let spaces: [tiler_Space]
  let visible: [tiler_Space]
  let screens: [UInt32]

  init(_ topology: SpaceTopology, retaining previous: [TilingLayoutID] = []) {
    // Screen names need a shared namespace with WindowServer aliases.
    // Keep slots live until reconciliation has read the previous assignments.
    let names = Set(topology.displaysByID.keys)
      .union(topology.visibleSpaceIDByDisplayID.keys)
      .union(topology.spacesByID.values.map(\.displayID))
      .union(previous.map(\.displayID)).sorted()
    let lookup = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, UInt32($0 + 1)) })
    tokens = lookup
    func token(_ name: String) -> UInt32 { lookup[name]! }
    let candidates = topology.spacesByID.keys.flatMap { space in
      topology.displaysByID.keys.map { TilingLayoutID(spaceID: space, displayID: $0) }
    }
    keys = Set(previous).union(candidates).sorted()
    self.topology = topology
    spaces = topology.spacesByID.values.sorted { $0.id < $1.id }.map {
      .init(id: $0.id, display: token($0.displayID), normal: flag($0.type == .normal))
    }
    visible = topology.visibleSpaceIDByDisplayID.map {
      .init(id: $0.value, display: token($0.key), normal: 0)
    }
    screens = topology.displaysByID.keys.sorted().map { token($0) }
  }

  func flags() -> [UInt32] {
    let count = spaces.count * (1 + screens.count)
    var output = Array(repeating: UInt32(0), count: count)
    requireParity(
      swm_topology(
        spaces, spaces.count, visible, visible.count, screens, screens.count, nil, 0, 0, &output,
        count) == 1, "topology")
    return keys.map { k in
      guard let i = spaces.firstIndex(where: { $0.id == k.spaceID }),
        let j = screens.firstIndex(of: token(k.displayID))
      else { return 0 }
      return output[i * (1 + screens.count) + 1 + j]
    }
  }

  func facts(
    _ windows: [TilingWindowSnapshot], slots: [tiler_Slot], previous: [UInt32: UInt32],
    moving: Set<UInt32>, interacting: Set<UInt32>, manual: [UInt32: Bool]
  ) -> [tiler_Facts] {
    var normal = [UInt64]()
    normal.reserveCapacity(windows.count)
    var result = windows.map { w -> tiler_Facts in
      var count: UInt32 = 0
      var space: UInt64 = 0
      var fullscreen = false
      for id in topology.spaceIDsByWindowID[w.id] ?? [] {
        switch topology.spacesByID[id]?.type {
        case .normal:
          count += 1
          space = id
        case .fullscreen: fullscreen = true
        default: break
        }
      }
      normal.append(space)
      let display = w.displayID.map { tokens[$0] ?? UInt32.max } ?? 0
      return .init(
        id: w.id, current: 0, previous: previous[w.id] ?? 0, display: display,
        normal: count, fullscreen: flag(fullscreen),
        standard: flag(w.subrole == "AXStandardWindow"), movable: flag(w.isMovable),
        resizable: flag(w.isResizable),
        minimized: flag(w.isMinimized), dialog: flag(w.isDialog),
        missing: flag(w.hasUnavailableFacts),
        moving: flag(moving.contains(w.id)), interacting: flag(interacting.contains(w.id)),
        manual: policy(manual[w.id].map { !$0 }))
    }
    requireParity(
      swm_assign_slots(slots, slots.count, normal, normal.count, &result, windows.count) == 1,
      "slot assignment")
    return result
  }
}

struct Layout {
  var nodes = [tiler_Node]()
  var focus: UInt32 = 0
  var settings: TilingLayoutSettings

  mutating func plan(
    _ rows: [tiler_Assignment], slot: UInt32, bounds: CGRect, spacing: SpaceSettings = .defaults,
    minima: [UInt32: CGSize] = [:]
  ) -> Frames? {
    let n = nodes.count
    var active = Array(repeating: tiler_Node(), count: n)
    var frames = Array(repeating: tiler_Rect(), count: n)
    var hidden = Array(repeating: UInt32(0), count: rows.count)
    var state = tiler_State()
    state.bounds = tiler_Rect(bounds)
    state.config.gap = Double(spacing.gap)
    state.config.top = Double(spacing.padding.top)
    state.config.bottom = Double(spacing.padding.bottom)
    state.config.left = Double(spacing.padding.left)
    state.config.right = Double(spacing.padding.right)
    state.config.minima = flag(!minima.isEmpty)
    for i in nodes.indices where nodes[i].id != 0 {
      let size = minima[nodes[i].id] ?? .zero
      nodes[i].width = size.width
      nodes[i].height = size.height
    }
    state.config.mode = modes.firstIndex(of: settings.selection).map(UInt32.init)!
    state.config.edge = edges.firstIndex(of: settings.masterPlacement).map(UInt32.init)!
    state.config.ratio = settings.masterRatio
    state.preserve = flag(settings.preserveSplitDirections)
    let status = swm_plan(
      &state, 1, &nodes, n, rows, rows.count, slot, &hidden, rows.count, &active, n, &frames, n)
    requireParity(status == 1 || status == 2, "plan ABI")
    guard status == 1 else { return nil }
    var result = Frames()
    for i in 0..<Int(state.used) where active[i].id != 0 {
      result[active[i].id] = frames[i].rect
    }
    return result
  }

  mutating func fit(_ assignments: [tiler_Assignment], slot: UInt32, pending: UInt32) {
    let capacity = max(nodes.count, 2 * assignments.count)
    var tree = Array(repeating: tiler_Node(), count: capacity)
    var scratch = tree
    var drops = Array(repeating: UInt32(0), count: capacity)
    let result = swm_fit(
      assignments, assignments.count, slot, settings.splitRatio, pending, &focus, 1,
      nodes, nodes.count, &tree, capacity, &scratch, capacity, &drops, capacity)
    requireParity(result > 0 && result <= capacity + 1, "fit \(slot) status \(result)")
    nodes = Array(tree.prefix(Int(result) - 1))
  }
}
