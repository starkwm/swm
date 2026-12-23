import CoreGraphics

let dispositions: [WindowDisposition?] = [
  nil, .pending, .excluded(.unsupportedSubrole), .excluded(.notMovable), .floating(.notResizable),
  .floating(.multipleSpaces), .floating(.dialog), .excluded(.minimized), .tiled,
  .excluded(.nativeFullscreen),
]

// Exactly one authoritative state. Checked mode additionally runs the verifier.
package struct ShellBackend {
  private let mode: String
  private var reference: TilingModel?
  private var independent: EventMachine?
  private var verifier: CheckedBackend
  package var usesSwiftModel: Bool { reference != nil }
  package var checkedInputs: Int { verifier.accepted }
  package var fellBack: Bool { verifier.fellBack }

  package init(activeSpaceID: UInt64?, mode: String?) {
    self.mode = mode ?? "swift"
    verifier = CheckedBackend(activeSpaceID: activeSpaceID, enabled: mode == "checked")
    if mode == "blood" {
      independent = EventMachine()
      independent?.state.current = activeSpaceID ?? 0
      independent?.state.last = activeSpaceID ?? 0
    } else {
      reference = TilingModel(activeSpaceID: activeSpaceID)
    }
  }

  package mutating func update(_ input: TilingInput) -> TilingUpdate {
    if let result = reference?.update(input) {
      guard mode == "checked" else { return result }
      let update = verifier.update(input, reference: result)
      #if CHECK_BLOOD
        precondition(!verifier.fellBack)
      #endif
      return update
    }
    precondition(blood_thread_enter() == 0)
    defer { blood_thread_leave() }
    let result = independent!.update(input)
    // Rule parsing is transactional. Preserve the old table on rejection.
    if independent!.unsupported {
      independent!.unsupported = false
      return TilingUpdate(result: .ignored)
    }
    return result
  }

  package var rules: [WindowRule] { reference?.rules ?? independent!.table.rules }
  package var defaults: TilingLayoutState {
    reference?.defaults ?? Layout(settings: independent!.defaults).snapshot([])
  }
  package var spaceSettings: SpaceSettingsStore {
    if let reference { return reference.spaceSettings }
    var store = SpaceSettingsStore()
    store.restore(independent!.space)
    return store
  }
  package var activeSpace: (current: UInt64?, last: UInt64?) {
    if let reference { return (reference.activeSpace.current, reference.activeSpace.last) }
    let s = independent!.state
    return (s.current == 0 ? nil : s.current, s.last == 0 ? nil : s.last)
  }
  package var scheduledTimers: Set<TilingTimer> {
    if let reference { return reference.scheduledTimers }
    var timers = Set<TilingTimer>()
    if independent!.state.timer != 0 { timers.insert(.reconcile) }
    if independent!.state.polling != 0 { timers.insert(.membershipPoll) }
    return timers
  }
  package var layouts: [TilingLayoutID: TilingLayoutState] {
    if let reference { return reference.layouts }
    let b = independent!
    return Dictionary(uniqueKeysWithValues: b.layouts.map { ($0.key, b.snapshot($0.key)!) })
  }
  package var attemptIDs: [TilingLayoutID] {
    if let reference { return Array(reference.dwindleAttempts.keys) }
    return Array(independent!.attempts.keys)
  }
  package var windowLayouts: [UInt32: TilingLayoutID?] {
    if let reference { return reference.windows.mapValues(\.layoutID) }
    return independent!.prior.mapValues(independent!.key)
  }
  package func layoutID(of id: UInt32) -> TilingLayoutID? {
    if let reference { return reference.layoutID(of: id) }
    return independent!.key(independent!.prior[id] ?? 0)
  }
  package func layoutIDs(for space: UInt64) -> [TilingLayoutID] {
    reference?.layoutIDs(for: space)
      ?? independent!.layouts.keys.filter { $0.spaceID == space }.sorted()
  }
  package func layoutState(for space: UInt64) -> TilingLayoutState? {
    if let reference { return reference.layoutState(for: space) }
    return layoutIDs(for: space).first.flatMap(independent!.snapshot)
  }
  package func isWindowTiled(_ id: UInt32) -> Bool {
    if let reference { return reference.isWindowTiled(id) }
    guard let k = layoutID(of: id), let l = independent!.layouts[k] else { return false }
    return l.settings.selection != .float && !independent!.hidden(k).contains(id)
  }
  package func tilingStatus(for id: UInt32) -> WindowDisposition? {
    if let reference { return reference.tilingStatus(for: id) }
    let b = independent!
    guard let row = b.rows.first(where: { $0.id == id }) else { return nil }
    let status = dispositions[Int(row.kind)]
    guard status == .tiled else { return status }
    if b.decisions[id]?.floating == 1 { return .floating(b.manual[id] == true ? .manual : .rule) }
    guard let k = b.key(row.layout), let l = b.layouts[k] else { return .pending }
    return l.settings.selection == .float ? .floating(.floatLayout) : .tiled
  }
  package mutating func layoutPlan(for k: TilingLayoutID) -> [UInt32: CGRect]? {
    if reference != nil { return reference!.layoutPlan(for: k) }
    let b = independent!
    guard var l = b.layouts[k], l.settings.selection != .float, b.visible.contains(k),
      let bounds = b.topology?.displaysByID[k.displayID]?.visibleFrame,
      let index = b.keys.firstIndex(of: k)
    else { return nil }
    precondition(blood_thread_enter() == 0)
    defer { blood_thread_leave() }
    return l.plan(
      b.rows, slot: UInt32(index + 1), bounds: bounds, spacing: b.settings(k.spaceID),
      minima: b.minima)
  }
  package func masterWindowID(inLayoutContaining id: UInt32) -> UInt32? {
    if let reference { return reference.masterWindowID(inLayoutContaining: id) }
    guard let k = layoutID(of: id), independent!.layouts[k]?.settings.selection == .master else {
      return nil
    }
    return independent!.available(k, floating: false).first
  }
  package func floatingSwapCandidates(for id: UInt32) -> [UInt32]? {
    if let reference { return reference.floatingSwapCandidates(for: id) }
    let b = independent!
    guard let k = layoutID(of: id), b.visible.contains(k),
      b.layouts[k]?.settings.selection == .float || b.decisions[id]?.floating == 1
    else { return nil }
    return b.available(k, floating: true)
  }
  package func cycledWindowID(
    from id: UInt32?, in direction: CycleDirection, fallbackSpaceID: UInt64?
  ) -> UInt32? {
    if let reference {
      return reference.cycledWindowID(from: id, in: direction, fallbackSpaceID: fallbackSpaceID)
    }
    let b = independent!
    let source = id.flatMap { window -> TilingLayoutID? in
      if let k = layoutID(of: window) { return k }
      guard let row = b.rows.first(where: { $0.id == window }), let k = b.key(row.fixed),
        b.layouts[k]?.settings.selection == .float
      else { return nil }
      return k
    }
    guard let k = source ?? b.visible.first(where: { $0.spaceID == fallbackSpaceID }) else {
      return nil
    }
    var ids = b.available(k, floating: false)
    if b.layouts[k]?.settings.selection == .float {
      ids += b.rows.filter { b.key($0.fixed) == k }.map(\.id).sorted()
    }
    guard let id, source != nil else { return direction == .next ? ids.first : ids.last }
    guard ids.count > 1, let i = ids.firstIndex(of: id) else { return nil }
    return ids[(i + (direction == .next ? 1 : ids.count - 1)) % ids.count]
  }
}

extension EventMachine {
  func snapshot(_ k: TilingLayoutID) -> TilingLayoutState? {
    layouts[k]?.snapshot(Set(rows.filter { key($0.layout) == k && $0.omitted != 0 }.map(\.id)))
  }
  func available(_ k: TilingLayoutID, floating: Bool) -> [UInt32] {
    guard let l = snapshot(k) else { return [] }
    return (l.tree?.windowIDs ?? []).filter {
      !l.omittedWindowIDs.contains($0)
        && (l.selection == .float || (decisions[$0]?.floating == 1) == floating)
    }
  }
}

extension Layout {
  func snapshot(_ omitted: Set<UInt32>) -> TilingLayoutState {
    .init(
      selection: settings.selection, masterRatio: settings.masterRatio,
      masterPlacement: settings.masterPlacement,
      splitRatio: settings.splitRatio, preserveSplitDirections: settings.preserveSplitDirections,
      tree: nodes.isEmpty ? nil : decodeTree(nodes, nodes.count - 1), omittedWindowIDs: omitted,
      focusedWindowID: focus == 0 ? nil : focus)
  }
}
