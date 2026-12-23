import CoreGraphics

private let selections = modes + [.float]

extension tiler_Preferences {
  init(_ s: TilingLayoutSettings, focus: UInt32 = 0) {
    self.init(
      master: s.masterRatio, split: s.splitRatio,
      mode: UInt32(selections.firstIndex(of: s.selection)!),
      edge: UInt32(edges.firstIndex(of: s.masterPlacement)!),
      preserve: flag(s.preserveSplitDirections), focus: focus)
  }

  var settings: TilingLayoutSettings {
    .init(
      selection: selections[Int(mode)], masterRatio: master,
      masterPlacement: edges[Int(edge)], splitRatio: split,
      preserveSplitDirections: preserve != 0)
  }
}

// Mutate only after checking for a unique reference. No Swift buffer
// is retained by Blood. Only the last owner frees the committed generation.
private final class Generation {
  let handle: UInt64
  let sizes: (layouts: Int, nodes: Int, windows: Int, tasks: Int)

  private init(_ handle: UInt64, sizes: (Int, Int, Int, Int)) {
    self.handle = handle
    self.sizes = sizes
  }

  private static func encodeWindows(_ m: EventMachine) -> [tiler_SavedWindow] {
    // During placement the previous assignments and the new decisions can
    // describe different sets of windows. Keep both until finish reconciles.
    let ids = Set(m.prior.keys).union(m.decisions.keys).union(m.manual.keys)
      .union(m.minima.keys).union(m.moving).union(m.unavailable).union(m.previousFloating)
    let assigned = Dictionary(uniqueKeysWithValues: m.rows.map { ($0.id, $0) })
    return (m.rows.map(\.id) + ids.subtracting(assigned.keys).sorted()).map { id in
      var bits = flag(m.prior[id] != nil)
      bits |= flag(m.decisions[id] != nil) << 1
      bits |= flag(m.minima[id] != nil) << 2
      bits |= flag(m.moving.contains(id)) << 3
      bits |= flag(m.unavailable.contains(id)) << 4
      bits |= flag(m.previousFloating.contains(id)) << 5
      let size = m.minima[id] ?? .zero
      let fields = tiler_WindowFields(
        width: size.width, height: size.height,
        assignment: assigned[id] ?? tiler_Assignment(),
        id: id, flags: bits, prior: m.prior[id] ?? 0, manual: policy(m.manual[id]))
      return tiler_SavedWindow(fields: fields, decision: m.decisions[id] ?? tiler_Decision())
    }
  }

  static func commit(_ m: EventMachine, slots: [TilingLayoutID: UInt32], previous: Generation?)
    -> Generation
  {
    var header = tiler_Ledger()
    header.events = m.state
    header.defaults = tiler_Preferences(m.defaults)
    header.pending = m.pending
    var nodes = [tiler_Node]()
    let layouts = m.keys.map { k in
      let layout = m.layouts[k]
      if let layout { nodes += layout.nodes }
      let fields = tiler_LayoutFields(
        settings: tiler_Preferences(layout?.settings ?? m.defaults, focus: layout?.focus ?? 0),
        attempt: m.attempts[k] ?? tiler_Attempt(), count: UInt32(layout?.nodes.count ?? 0),
        present: flag(layout != nil) | (flag(m.visible.contains(k)) << 1))
      var saved = tiler_SavedLayout(
        fields: fields, bounds: tiler_Rect(), spacing: tiler_SavedSpacing())
      if let context = m.contexts[k] {
        saved.fields.present |= 4
        saved.bounds = tiler_Rect(context.bounds)
        let original = encodeNodes(
          context.tree, ids: [], minima: context.minimumSizes, markMinimum: true)
        let p = context.settings.padding
        saved.spacing = tiler_SavedSpacing(
          gap: Int64(context.settings.gap), top: Int64(p.top), bottom: Int64(p.bottom),
          left: Int64(p.left), right: Int64(p.right), count: UInt64(original.count))
        nodes += original
      }
      return saved
    }
    let windows = previous == nil ? encodeWindows(m) : []
    let tasks = m.follow.map { item -> tiler_Follow in
      switch item {
      case .reflowVisibleSpaces: return tiler_Follow()
      case .reflowLayouts(let id, let origin): return tiler_Follow(id: id, slot: slots[origin]!)
      }
    }
    let handle = swm_save(
      previous?.handle ?? 0,
      &header, 1, layouts, layouts.count, nodes, nodes.count, windows, windows.count, tasks,
      tasks.count)
    precondition(handle != 0, "Blood state commit failed")
    if let previous, previous.handle == handle { return previous }
    return Generation(
      handle,
      sizes: (layouts.count, nodes.count, previous?.sizes.windows ?? windows.count, tasks.count))
  }

  deinit {
    let status = swm_drop(handle)
    precondition(status == 1)
  }

  func restore(into m: inout EventMachine, names: [TilingLayoutID], layoutTarget: UInt32?) {
    var header = tiler_Ledger()
    var layouts = Array(repeating: tiler_SavedLayout(), count: sizes.layouts)
    var nodes = Array(repeating: tiler_Node(), count: sizes.nodes)
    var windows = Array(repeating: tiler_SavedWindow(), count: sizes.windows)
    var tasks = Array(repeating: tiler_Follow(), count: sizes.tasks)
    let result = swm_load(
      handle, &header, 1, &layouts, sizes.layouts, &nodes, sizes.nodes,
      &windows, sizes.windows, &tasks, sizes.tasks)
    precondition(result == 1, "Blood state restore failed")
    m.state = header.events
    m.defaults = header.defaults.settings
    m.pending = header.pending
    m.keys = Array(names.prefix(sizes.layouts))
    var cursor = 0
    for (k, saved) in zip(m.keys, layouts) {
      let row = saved.fields
      if row.present & 2 != 0 { m.visible.append(k) }
      if row.attempt.valid != 0 { m.attempts[k] = row.attempt }
      let end = cursor + Int(row.count)
      if row.present & 1 != 0 {
        m.layouts[k] = Layout(
          nodes: Array(nodes[cursor..<end]), focus: row.settings.focus,
          settings: row.settings.settings)
      }
      cursor = end + Int(saved.spacing.count)
      if row.present & 4 != 0 {
        let p = saved.spacing
        let original = Array(nodes[end..<cursor])
        let padding = SpacePadding(
          top: Int(p.top), bottom: Int(p.bottom), left: Int(p.left), right: Int(p.right))
        var minima = [UInt32: CGSize]()
        for n in original where n.id != 0 && n.direction != 0 {
          minima[n.id] = CGSize(width: n.width, height: n.height)
        }
        m.contexts[k] = DwindleContext(
          tree: original.isEmpty ? nil : decodeTree(original, original.count - 1),
          bounds: saved.bounds.rect, settings: SpaceSettings(padding: padding, gap: Int(p.gap)),
          minimumSizes: minima)
      }
    }
    for window in windows {
      let w = window.fields
      let id = w.id
      if w.assignment.id != 0 { m.rows.append(w.assignment) }

      if w.flags & 4 != 0 { m.minima[id] = CGSize(width: w.width, height: w.height) }
      if let layoutTarget, layoutTarget != id { continue }
      if w.flags & 1 != 0 { m.prior[id] = w.prior }
      if w.flags & 2 != 0 { m.decisions[id] = window.decision }
      if w.flags & 8 != 0 { m.moving.insert(id) }
      if w.flags & 16 != 0 { m.unavailable.insert(id) }
      if w.flags & 32 != 0 { m.previousFloating.insert(id) }
      if w.manual != 0 { m.manual[id] = w.manual == 1 }
    }
    m.follow = tasks.map {
      $0.slot == 0 ? .reflowVisibleSpaces : .reflowLayouts(of: $0.id, from: names[Int($0.slot) - 1])
    }
    if header.append_visible != 0 { m.follow.append(.reflowVisibleSpaces) }
  }

  func increment(_ input: TilingInput) -> TilingUpdate? {
    let signal: Signal
    var arg: UInt32 = 0
    var space: UInt64 = 0
    switch input {
    case .windowFocused(let id):
      signal = .focus
      arg = id
    case .windowFrameChanged(let id):
      signal = .frame
      arg = id
    case .timerFired(let timer): signal = timer == .reconcile ? .reconcileTimer : .pollTimer
    case .activeSpaceChanged(let id):
      signal = .activate
      space = id
    case .activeSpaceUnavailable: signal = .invalidate
    case .command(.reconcile(let reflow)):
      signal = .request
      arg = flag(reflow)
    default: return nil
    }
    var e = tiler_Event(kind: signal.rawValue, arg: arg, space: space)
    var work = [UInt32](repeating: 0, count: 6)
    let result = swm_increment(handle, &e, 1, &work, 6)
    precondition(result == 1)
    var output = TilingUpdate()
    for tag in work.prefix(5) where tag != 0 {
      switch Work(rawValue: tag) {
      case .schedule: output.effects.append(.schedule(.reconcile, after: .zero))
      case .cancel: output.effects.append(.cancel(.reconcile))
      case .snapshot:
        output.effects.append(.readSnapshot(ruleTargets: .init(rawValue: Int(work[5]))))
      case .membership: output.effects.append(.readMembership)
      case .poll: output.effects.append(.schedule(.membershipPoll, after: .milliseconds(250)))
      default: preconditionFailure("Unexpected incremental work")
      }
    }
    return output
  }
}

// Only typed platform payloads and the names behind ABI tokens stay in Swift.
// EventMachine is temporary scratch for one update or read.
struct NativeMachine {
  private var generation: Generation?
  private var names = [TilingLayoutID]()
  private let incremental: Bool
  private let initial: UInt64
  private(set) var space = SpaceSettingsSnapshot(defaults: .defaults, bySpaceID: [:])
  private var topology: SpaceTopology?
  private var waiting: TilingSnapshot?
  private(set) var table = RuleTable()
  var unsupported = false
  private(set) var increments = 0
  private(set) var layoutUpdates = 0

  // Zero requests just assignments and minima. Edits also need the source
  // window's previous slot and floating decision. Neither changes records.
  private func layoutTarget(_ input: TilingInput) -> UInt32? {
    guard case .command(let command) = input else { return nil }
    switch command {
    case .setLayout, .changeMasterRatio, .setMasterPlacement, .cycleMasterPlacement,
      .changeSplitRatio, .setSplitDirectionPreservation, .restoreLayoutSettings,
      .reflow, .setGap, .setPadding, .restoreSpaceSettings, .cancelAnimations:
      return 0
    case .swapWindow(let id, _, _), .swapWindowInOrder(let id, _), .swapWindowWithMaster(let id),
      .changeDwindleSplitRatio(_, let id), .toggleDwindleSplit(let id), .swapDwindleSplit(let id):
      return id
    case .setWindowLayout, .setRules, .reconcile: return nil
    }
  }

  init(activeSpaceID: UInt64? = nil, incremental: Bool = true) {
    initial = activeSpaceID ?? 0
    self.incremental = incremental
  }

  var status: tiler_LoopState {
    guard let generation else { return read().state }
    var state = tiler_LoopState()
    let result = swm_status(generation.handle, &state, 1)
    precondition(result == 1)
    return state
  }

  func owner(_ id: UInt32) -> TilingLayoutID? {
    guard let generation else { return nil }
    let result = swm_owner(generation.handle, id)
    precondition(result != 0)
    return result == 1 ? nil : names[Int(result - 2)]
  }

  func read(layoutTarget: UInt32? = nil) -> EventMachine {
    var m = EventMachine()
    m.state.current = initial
    m.state.last = initial
    generation?.restore(into: &m, names: names, layoutTarget: layoutTarget)
    m.space = space
    m.topology = topology
    m.waiting = waiting
    m.table = table
    return m
  }

  mutating func update(_ input: TilingInput) -> TilingUpdate {
    let unique = incremental && isKnownUniquelyReferenced(&generation)
    if unique, let result = generation?.increment(input) {
      increments += 1
      return result
    }
    let target = unique ? layoutTarget(input) : nil
    var m = read(layoutTarget: target)
    let result = m.update(input)
    unsupported = m.unsupported
    if unsupported { return result }
    names = m.keys
    var slots = [TilingLayoutID: UInt32]()
    if !m.follow.isEmpty {
      slots = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, UInt32($0 + 1)) })
    }
    for case .reflowLayouts(_, let origin) in m.follow where slots[origin] == nil {
      names.append(origin)
      slots[origin] = UInt32(names.count)
    }
    if target != nil { layoutUpdates += 1 }
    generation = Generation.commit(m, slots: slots, previous: target == nil ? nil : generation)
    topology = m.topology
    waiting = m.waiting
    space = m.space
    table = m.table
    return result
  }
}
