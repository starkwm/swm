import CoreGraphics

private let dispositions: [WindowDisposition?] = [
  nil, .pending, .excluded(.unsupportedSubrole), .excluded(.notMovable), .floating(.notResizable),
  .floating(.multipleSpaces), .floating(.dialog), .excluded(.minimized), .tiled,
  .excluded(.nativeFullscreen),
]

private let displays = ["A", "B"]
private let keys = [10, 11, 12].flatMap { space in
  displays.map { TilingLayoutID(spaceID: UInt64(space), displayID: $0) }
}

private func token(_ display: String?) -> UInt32 {
  guard let display else { return 0 }
  return displays.firstIndex(of: display).map { UInt32($0 + 1) } ?? 3
}

private func key(_ slot: UInt32) -> TilingLayoutID? { slot == 0 ? nil : keys[Int(slot) - 1] }

// Reuse the phase 2 Blood topology computation. No Swift model decisions
// are fed back into the experimental layouts.
private struct Snapshot {
  let topology: SpaceTopology
  let spaces: [tiler_Space]
  let visible: [tiler_Space]
  let screens: [UInt32]

  init(_ topology: SpaceTopology) {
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
    let display = token(w.displayID)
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

private struct Layout {
  var nodes = [tiler_Node]()
  var focus: UInt32 = 0
  var settings: TilingLayoutSettings

  mutating func plan(_ rows: [tiler_Assignment], slot: UInt32, bounds: CGRect) -> Frames? {
    let n = nodes.count
    var active = Array(repeating: tiler_Node(), count: n)
    var frames = Array(repeating: tiler_Rect(), count: n)
    var hidden = Array(repeating: UInt32(0), count: rows.count)
    var state = tiler_State()
    state.bounds = tiler_Rect(bounds)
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

private struct Session {
  var model = TilingModel()
  var table = RuleTable()
  var layouts = [TilingLayoutID: Layout]()
  var prior = [UInt32: UInt32]()
  var decisions = [UInt32: tiler_Decision]()
  var moving = Set<UInt32>()
  var pending: UInt32 = 0
  var last: SpaceTopology?
  var checks = 0

  init() {
    model.defaults.selection = .dwindle
    model.defaults.splitRatio = 0.6
  }

  mutating func focus(_ id: UInt32) {
    model.windowDidFocus(id)
    pending = 0
    if decisions[id]?.floating == 1 { return }
    if let k = key(prior[id] ?? 0) { layouts[k]?.focus = id } else { pending = id }
  }

  mutating func run(
    _ windows: [TilingWindowSnapshot], _ topology: SpaceTopology,
    interacting: Set<UInt32> = [], manual: [UInt32: Bool] = [:],
    reply: WindowRulePlacementResult = .applied, after: [TilingWindowSnapshot]? = nil
  ) {
    let label = "snapshot \(checks)"
    let snap = Snapshot(topology)
    let n = keys.count
    let slots = zip(keys, snap.flags()).map { k, bits in
      tiler_Slot(
        space: k.spaceID, display: token(k.displayID), available: bits & 1,
        visible: (bits >> 1) & 1,
        floating: flag((layouts[k]?.settings.selection ?? model.defaults.selection) == .float))
    }
    let previous = keys.map { flag(layouts[$0] != nil) }
    var sources = Array(repeating: UInt32(0), count: n)
    requireParity(
      swm_layouts(slots, n, snap.spaces, snap.spaces.count, previous, n, &sources, n) == 1, label)
    model.rules = table.rules
    for w in windows { model.windows[w.id, default: WindowRecord()].manualFloating = manual[w.id] }
    let start = model.beginReconcile(windows: windows, topology: topology)
    var effects = [TilingEffect]()
    let context = RulePlacementContext(
      interactingWindowIDs: interacting, spaceIDs: snap.spaces.map(\.id), displayIDs: displays)
    model.applyRulePlacements(
      start.actions, windows: windows, topology: topology, context: context, effects: &effects)
    for case .placeWindow(let p, let id, _, _) in effects {
      model.finishRulePlacement(p, for: id, result: reply)
    }
    let placed = model.takeRuleMovedWindowIDs()
    var requests = [TilingEffect]()
    let targets = table.targets(in: displays)
    var next = [UInt32: tiler_Decision]()
    for w in windows.sorted(by: { $0.id < $1.id }) {
      let id = w.id
      let rules = table.encode(w)
      var facts = snap.facts(
        w, previous: prior[id] ?? 0, moving: moving.contains(id),
        interacting: interacting.contains(id), manual: manual[id])
      var d = decisions[id] ?? tiler_Decision()
      requireParity(
        swm_rules(
          rules, rules.count, &facts, 1, slots, n, snap.spaces, snap.spaces.count, targets,
          targets.count, flag(reply == .deferred), &d, 1) == 1, label)
      next[id] = d
      let record = model.windows[id]!
      requireParity(
        table.decode(d.applied) == (record.appliedPlacement ?? .init())
          && placed.contains(id) == (d.moved != 0), "\(label) applied \(id)")
      requireParity(
        d.floating == flag(record.floatingOverride) && d.manage == policy(start.actions[id]?.manage)
          && table.decode(d.desired) == start.actions[id]?.placement, "\(label) rules \(id)")
      let p = table.decode(d.request)
      if !p.isEmpty { requests.append(.prepareForSynchronousMutation(id)) }
      if let index = p.space {
        requests.append(.moveToSpace(id, index: index))
        moving.insert(id)
      } else if let dest = key(d.destination) {
        requests.append(.placeWindow(p, id, destination: dest, settings: .defaults))
      }
    }
    requireParity(
      requests == effects && moving == model.movingWindowIDs,
      "\(label) requests \(requests) expected \(effects)")
    let oldDecisions = decisions
    decisions = next
    let live = after ?? windows
    let facts = live.map {
      snap.facts(
        $0, previous: prior[$0.id] ?? 0, moving: moving.contains($0.id), interacting: false,
        manual: manual[$0.id])
    }
    let count = live.count
    let resolved = live.map { decisions[$0.id]! }
    var rows = Array(repeating: tiler_Assignment(), count: count)
    requireParity(swm_classify(facts, count, resolved, count, sources, n, &rows, count) == 1, label)
    effects.removeAll()
    model.reconcile(
      start, windows: live, topology: topology, placedWindowIDs: placed, effects: &effects)
    // Compare the two ordered reconciliation effects, including IDs that closed.
    let ids = Array(
      Set(prior.keys).union(live.map(\.id)).union(last?.spaceIDsByWindowID.keys.map { $0 } ?? [])
    ).sorted()
    let minimized = Set(live.filter(\.isMinimized).map(\.id))
    let changes = ids.map { id in
      tiler_Change(
        previous: prior[id] ?? 0, floating: oldDecisions[id]?.floating ?? 0,
        membership_changed: flag(last?.spaceIDsByWindowID[id] != topology.spaceIDsByWindowID[id]),
        minimized: flag(minimized.contains(id)), moved: decisions[id]?.moved ?? 0)
    }
    let allRows = ids.map { id in rows.first(where: { $0.id == id }) ?? tiler_Assignment() }
    let changed =
      last.map {
        $0.displaysByID != topology.displaysByID
          || $0.visibleSpaceIDByDisplayID != topology.visibleSpaceIDByDisplayID
          || $0.spacesByID != topology.spacesByID
      } ?? false
    var bits = Array(repeating: UInt32(0), count: ids.count)
    let status = swm_animations(
      changes, ids.count, allRows, ids.count, flag(changed), &bits, ids.count)
    requireParity(status == 1 || status == 2, label)
    func marked(_ bit: UInt32) -> Set<UInt32> {
      Set(zip(ids, bits).compactMap { id, mask in mask & bit == 0 ? nil : id })
    }
    let cancel: TilingEffect = status == 2 ? .cancelAllAnimations : .cancelAnimations(marked(1))
    requireParity(
      effects == [cancel, .retainAnimatedWindows(marked(2))],
      "\(label) animation effects \(effects)")
    last = topology
    prior.removeAll()
    for a in rows {
      let record = model.windows[a.id]!
      requireParity(
        record.disposition == dispositions[Int(a.kind)] && record.layoutID == key(a.layout)
          && record.fixedSizeLayoutID == key(a.fixed), "\(label) disposition \(a.id)")
      prior[a.id] = a.layout
    }
    requireParity(Set(model.windows.keys) == Set(prior.keys), label)
    var updated = [TilingLayoutID: Layout]()
    for (i, k) in keys.enumerated() where sources[i] != 0 {
      let source = Int(sources[i]) - 1
      let settings = source == n ? model.defaults.settings : layouts[keys[source]]!.settings
      var state = layouts[k] ?? Layout(settings: settings)
      state.fit(rows, slot: UInt32(i + 1), pending: pending)
      let visible = slots[i].visible != 0 && settings.selection != .float
      let actual =
        visible
        ? state.plan(
          rows, slot: UInt32(i + 1), bounds: topology.displaysByID[k.displayID]!.visibleFrame) : nil
      requireParity(actual == model.layoutPlan(for: k), "\(label) plan \(k)")
      let tree = state.nodes.isEmpty ? nil : decodeTree(state.nodes, state.nodes.count - 1)
      let omitted = Set(rows.filter { $0.layout == i + 1 && $0.omitted != 0 }.map(\.id))
      let reference = model.layouts[k]!
      requireParity(
        reference.tree == tree && reference.settings == state.settings
          && reference.omittedWindowIDs == omitted
          && state.focus == (reference.focusedWindowID ?? 0), "\(label) layout \(k)")
      updated[k] = state
    }
    layouts = updated
    requireParity(Set(layouts.keys) == Set(model.layouts.keys), label)
    if prior[pending] != 0 || decisions[pending]?.floating == 1 { pending = 0 }
    requireParity((model.pendingFocusedWindowID ?? 0) == pending, label)
    checks += 1
  }
}

private func window(
  _ id: UInt32, _ display: String? = "A", title: String? = nil,
  minimized: Bool = false, dialog: Bool = false, missing: Bool = false, movable: Bool = true,
  resizable: Bool = true, standard: Bool = true
) -> TilingWindowSnapshot {
  .init(
    id: id, displayID: display, subrole: standard ? "AXStandardWindow" : "AXSheet",
    isMinimized: minimized,
    isMovable: movable, isResizable: resizable, isDialog: dialog, hasUnavailableFacts: missing,
    app: "Editor", title: title)
}

private func world(
  _ windows: [TilingWindowSnapshot], _ membership: [UInt32: Set<UInt64>] = [:],
  screens: [String] = displays, shared: Bool = false, hidden: Bool = false
) -> SpaceTopology {
  var spaces = [UInt64: SpaceTopologyDescriptor]()
  for id: UInt64 in [10, 11, 12] {
    spaces[id] = .init(
      id: id, displayID: shared ? "Main" : (id == 11 ? "B" : "A"),
      type: id == 12 ? .fullscreen : .normal)
  }
  let visible: [String: UInt64] = shared ? ["Main": 10] : ["A": hidden ? 12 : 10, "B": 11]
  var ids = membership
  for w in windows where ids[w.id] == nil { ids[w.id] = w.displayID == "B" ? [11] : [10] }
  return .init(
    spacesByID: spaces, visibleSpaceIDByDisplayID: visible, spaceIDsByWindowID: ids,
    displaysByID: Dictionary(
      uniqueKeysWithValues: screens.map {
        ($0, .init(visibleFrame: CGRect(x: 0, y: 0, width: 1200, height: 800)))
      }))
}

func checkReconciliation() throws -> Int {
  var session = Session()
  let base = [window(7), window(1), window(3)]
  session.run(base, world(base))
  session.focus(1)
  let added = base + [window(9), window(2)]
  session.run(added, world(added))
  session.focus(9)
  session.run(added, world(added, screens: ["B"]))
  session.run(added, world(added))
  let changed = [
    window(7, "B"), window(1, minimized: true), window(2, missing: true), window(9), window(5),
  ]
  session.run(changed, world(changed, [9: [12]]))
  session.run(changed, world(changed, [9: [10, 11]]))
  session.focus(42)
  let arrived = base + [window(42)]
  session.run(arrived, world(arrived))
  session.run(arrived, world(arrived), manual: [42: true])
  session.run(arrived, world(arrived), manual: [42: false])
  session.run([], world([]))
  // A second display joins a shared Space, inheriting the first display's settings.
  session.run(base, world(base, screens: ["A"], shared: true))
  let first = keys[0]
  session.model.layouts[first]?.selection = .master
  session.layouts[first]?.settings = session.model.layouts[first]!.settings
  let split = base + [window(4, "B")]
  session.run(split, world(split, [4: [10]], shared: true))
  session.run(split, world(split))
  for mask in 0..<128 {
    let w = window(
      1, mask & 1 == 0 ? "A" : nil, minimized: mask & 2 != 0, dialog: mask & 4 != 0,
      missing: mask & 8 != 0, movable: mask & 16 == 0, resizable: mask & 32 == 0,
      standard: mask & 64 == 0)
    for ids: Set<UInt64> in [[], [10], [11], [10, 11], [12], [10, 12]] {
      session.run([w], world([w], [1: ids]))
    }
  }
  var total = session.checks
  let grid = "grid=2:1:1:0:1:1"
  for result: WindowRulePlacementResult in [.deferred, .failed, .applied] {
    var s = Session()
    let windows = [
      window(5, title: "Doc"), window(2, title: "Doc"), window(3, title: "Prefs", dialog: true),
    ]
    let rules = [["title=Doc", grid, "display=2"], ["title=Prefs", "manage=on"]]
    try s.table.load(rules)
    s.run(windows, world(windows, hidden: true))
    s.run(windows, world(windows), interacting: [2, 5])
    s.run(windows, world(windows), reply: result)
    s.run(windows, world(windows), manual: [5: true, 2: true])
    s.run(windows, world(windows), manual: [5: true, 2: true])
    try s.table.load([["title=Doc", grid, "manage=off", "display=99"]])
    s.run(windows, world(windows), manual: [5: false])
    try s.table.load([["title=Doc", grid, "manage=off"]])
    let blocked = [
      window(5, title: "Doc", minimized: true), window(2, title: "Doc", resizable: false),
      windows[2],
    ]
    s.run(blocked, world(blocked))
    s.run(windows, world(windows), manual: [5: false])
    try s.table.load([])
    s.run(windows, world(windows))
    try s.table.load(rules)
    let moved = [window(5, "B"), window(2, "B"), windows[2]]
    s.run(windows, world(windows, shared: true), after: moved)
    for index in [3, 99, 1, 2] {
      try s.table.load([["title=Doc", "space=\(index)", grid, "manage=off"]])
      s.run(windows, world(windows))
      s.run(windows, world(windows))
    }
    s.moving.removeAll()
    s.model.movingWindowIDs.removeAll()
    s.run(moved, world(moved))
    total += s.checks
  }
  return total
}
