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

  func flags(_ membership: Set<UInt64> = [], _ display: UInt32 = 0) -> [UInt32] {
    let count = spaces.count * (1 + screens.count)
    var output = Array(repeating: UInt32(0), count: count)
    requireParity(
      swm_topology(
        spaces, spaces.count, visible, visible.count, screens, screens.count, Array(membership),
        membership.count, display, &output, count) == 1, "topology")
    return keys.map { k in
      guard let i = spaces.firstIndex(where: { $0.id == k.spaceID }),
        let j = screens.firstIndex(of: token(k.displayID))
      else { return 0 }
      return output[i * (1 + screens.count) + 1 + j]
    }
  }

  func facts(
    _ w: TilingWindowSnapshot, previous: UInt32, moving: Bool, interacting: Bool, manual: Bool?
  ) -> tiler_Facts {
    let ids = topology.spaceIDsByWindowID[w.id] ?? []
    let display = w.displayID.map { tokens[$0] ?? UInt32.max } ?? 0
    let current = flags(ids, display).firstIndex(where: { $0 & 4 != 0 }).map { UInt32($0 + 1) } ?? 0
    let types = ids.compactMap { topology.spacesByID[$0]?.type }
    return .init(
      id: w.id, current: current, previous: previous, display: display,
      normal: UInt32(types.filter { $0 == .normal }.count),
      fullscreen: flag(types.contains(.fullscreen)),
      standard: flag(w.subrole == "AXStandardWindow"), movable: flag(w.isMovable),
      resizable: flag(w.isResizable),
      minimized: flag(w.isMinimized), dialog: flag(w.isDialog),
      missing: flag(w.hasUnavailableFacts),
      moving: flag(moving), interacting: flag(interacting), manual: policy(manual.map { !$0 }))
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
