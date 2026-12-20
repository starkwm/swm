import CoreGraphics

extension TilingModel {
  @discardableResult
  package mutating func setLayout(
    _ selection: LayoutSelection,
    for spaceID: UInt64,
    effects: inout [TilingEffect]
  ) -> Bool {
    let updated = updateLayouts(for: spaceID, reflowing: nil, effects: &effects) {
      $0.selection = selection
    }
    guard updated else { return false }

    applyLayoutSelection(selection, effects: &effects) {
      $0.reflow(spaceID: spaceID, effects: &$1)
    }
    return true
  }

  package mutating func setLayoutForSpaces(
    _ selection: LayoutSelection,
    effects: inout [TilingEffect]
  ) {
    effects.append(.cancelAllAnimations)
    updateAllLayouts(reflowing: nil, effects: &effects) { $0.selection = selection }
    applyLayoutSelection(selection, effects: &effects) { $0.reflowVisibleSpaces(effects: &$1) }
  }

  @discardableResult
  package mutating func changeMasterRatio(
    _ change: LayoutRatioChange,
    for spaceID: UInt64,
    effects: inout [TilingEffect]
  ) -> Bool {
    guard let state = layoutState(for: spaceID) else { return false }
    let ratio = change.applying(to: state.masterRatio)
    return updateLayouts(for: spaceID, reflowing: .master, effects: &effects) {
      $0.masterRatio = ratio
    }
  }

  package mutating func changeMasterRatioForAllSpaces(
    _ change: LayoutRatioChange,
    effects: inout [TilingEffect]
  ) {
    let ratio = change.applying(to: defaults.masterRatio)
    updateAllLayouts(reflowing: .master, effects: &effects) { $0.masterRatio = ratio }
  }

  @discardableResult
  package mutating func setMasterPlacement(
    _ placement: MasterPlacement,
    for spaceID: UInt64,
    effects: inout [TilingEffect]
  ) -> Bool {
    updateLayouts(for: spaceID, reflowing: .master, effects: &effects) {
      $0.masterPlacement = placement
    }
  }

  @discardableResult
  package mutating func cycleMasterPlacement(
    _ direction: CycleDirection,
    for spaceID: UInt64,
    effects: inout [TilingEffect]
  ) -> MasterPlacement? {
    guard let state = layoutState(for: spaceID) else { return nil }
    let placement = state.masterPlacement.cycled(in: direction)
    updateLayouts(for: spaceID, reflowing: .master, effects: &effects) {
      $0.masterPlacement = placement
    }
    return placement
  }

  package mutating func setMasterPlacementForAllSpaces(
    _ placement: MasterPlacement,
    effects: inout [TilingEffect]
  ) {
    updateAllLayouts(reflowing: .master, effects: &effects) { $0.masterPlacement = placement }
  }

  @discardableResult
  package mutating func changeSplitRatio(
    _ change: LayoutRatioChange,
    for spaceID: UInt64,
    effects: inout [TilingEffect]
  ) -> Bool {
    guard let state = layoutState(for: spaceID) else { return false }
    let ratio = change.applying(to: state.splitRatio)
    return updateLayouts(for: spaceID, reflowing: .dwindle, effects: &effects) {
      $0.setSplitRatio(ratio)
    }
  }

  package mutating func changeSplitRatioForAllSpaces(
    _ change: LayoutRatioChange,
    effects: inout [TilingEffect]
  ) {
    let ratio = change.applying(to: defaults.splitRatio)
    updateAllLayouts(reflowing: .dwindle, effects: &effects) { $0.setSplitRatio(ratio) }
  }

  @discardableResult
  package mutating func setSplitDirectionPreservation(
    _ enabled: Bool,
    for spaceID: UInt64,
    effects: inout [TilingEffect]
  ) -> Bool {
    updateLayouts(for: spaceID, reflowing: .dwindle, effects: &effects) {
      $0.setPreserveSplitDirections(enabled)
    }
  }

  package mutating func setSplitDirectionPreservationForAllSpaces(
    _ enabled: Bool,
    effects: inout [TilingEffect]
  ) {
    updateAllLayouts(reflowing: .dwindle, effects: &effects) {
      $0.setPreserveSplitDirections(enabled)
    }
  }

  /// Restores layout settings saved before a config reload. Returns whether any layout changed.
  @discardableResult
  package mutating func restoreLayoutSettings(
    defaults savedDefaults: TilingLayoutSettings,
    byLayoutID saved: [TilingLayoutID: TilingLayoutSettings],
    effects: inout [TilingEffect]
  ) -> Bool {
    defaults.restore(savedDefaults)
    var changed = false
    for (layoutID, state) in layouts {
      let settings = saved[layoutID] ?? savedDefaults
      guard state.settings != settings else { continue }
      if state.selection != settings.selection {
        effects.append(.cancelAnimations(Set(state.tree?.windowIDs ?? [])))
      }
      layouts[layoutID]?.restore(settings)
      changed = true
    }
    return changed
  }

  package mutating func reflow(spaceID: UInt64, effects: inout [TilingEffect]) {
    applyPlans(for: layoutIDs(for: spaceID), effects: &effects)
  }

  package mutating func reflowVisibleSpaces(effects: inout [TilingEffect]) {
    guard let topology else { return }
    applyPlans(for: topology.visibleLayoutIDs.sorted(), effects: &effects)
  }

  /// The frames a layout places its windows in, or `nil` for float layouts and hidden Spaces.
  ///
  /// Resolves and stores the split directions of a dwindle layout that preserves them.
  package mutating func layoutPlan(for layoutID: TilingLayoutID) -> [CGWindowID: CGRect]? {
    guard var state = layouts[layoutID], state.selection != .float else { return nil }
    guard let topology, topology.visibleLayoutIDs.contains(layoutID) else { return nil }
    guard let display = topology.displaysByID[layoutID.displayID] else { return nil }

    let settings = spaceSettings.settings(for: layoutID.spaceID)
    if state.selection == .dwindle, state.preserveSplitDirections {
      state.tree = DwindleLayout().resolvingSplitDirections(
        in: state.tree,
        bounds: display.visibleFrame,
        settings: settings,
        hiding: hiddenWindowIDs(in: state),
        minimumSizes: minimumSizes
      )
      layouts[layoutID] = state
    }
    let activeTree = activeTree(of: state)

    switch state.selection {
    case .float:
      return nil
    case .master:
      return MasterLayout().layout(
        windowIDs: activeTree?.windowIDs ?? [],
        in: display.visibleFrame,
        settings: settings,
        masterRatio: state.masterRatio,
        placement: state.masterPlacement,
        minimumSizes: minimumSizes
      )
    case .monocle:
      return MonocleLayout().layout(
        windowIDs: activeTree?.windowIDs ?? [],
        in: display.visibleFrame,
        settings: settings
      )
    case .dwindle:
      return DwindleLayout().layout(
        tree: activeTree,
        in: display.visibleFrame,
        settings: settings,
        minimumSizes: minimumSizes
      )
    }
  }

  package mutating func applyPlans(
    for layoutIDs: some Sequence<TilingLayoutID>,
    effects: inout [TilingEffect]
  ) {
    for layoutID in layoutIDs {
      guard let frames = layoutPlan(for: layoutID) else {
        if let context = dwindleContext(layoutID), dwindleAttempts[layoutID]?.context != context {
          effects.append(.cancelAnimations(Set(context.tree?.windowIDs ?? [])))
          startDwindleAttempt(layoutID, context: context)
          effects.append(Self.unsatisfiedDwindleLog(layoutID))
        }
        continue
      }
      if layouts[layoutID]?.selection == .dwindle {
        applyDwindle(layoutID, frames: frames, effects: &effects)
      } else {
        effects.append(.applyFrames(frames))
      }
    }
  }

  /// Remembers the size a window kept when it refused to shrink to its tile, so later
  /// layouts make room for it.
  package mutating func recordRefusedFrame(
    for windowID: CGWindowID,
    target: CGRect,
    actual: CGRect,
    effects: inout [TilingEffect]
  ) {
    let tolerance: CGFloat = 1
    let previous = windows[windowID]?.minimumSize ?? .zero
    var minimum = previous
    if actual.width > target.width + tolerance {
      minimum.width = max(minimum.width, actual.width)
    }
    if actual.height > target.height + tolerance {
      minimum.height = max(minimum.height, actual.height)
    }
    guard minimum != previous else { return }

    windows[windowID, default: WindowRecord()].minimumSize = minimum
    effects.append(
      .log("window minimum size id: \(windowID) \(minimum.width)x\(minimum.height)", level: .debug)
    )
    // Refit once the whole dwindle batch reports, so every refusal in it shapes one layout.
    if let id = layoutID(of: windowID), let attempt = dwindleAttempts[id], attempt.isPending,
      attempt.context.tree?.windowIDs.contains(windowID) == true
    {
      dwindleAttempts[id]?.needsRefit = true
      return
    }
    scheduleReconcile(effects: &effects)
  }

  /// Handles the windows of a dwindle attempt reporting whether they reached their frames.
  package mutating func dwindleFramesDelivered(
    _ id: TilingLayoutID,
    attempt number: Int,
    results: [CGWindowID: Bool],
    effects: inout [TilingEffect]
  ) {
    guard var attempt = dwindleAttempts[id], attempt.number == number else { return }
    attempt.isPending = false
    defer { dwindleAttempts[id] = attempt }
    if attempt.needsRefit {
      scheduleReconcile(effects: &effects)
      return
    }
    guard dwindleContext(id) == attempt.context else { return }
    attempt.verified = results.values.allSatisfy { $0 }
    if !attempt.verified { effects.append(Self.unsatisfiedDwindleLog(id)) }
  }

  /// Stops every animation and forgets the dwindle attempts, so the next plans apply again.
  package mutating func cancelAllAnimations(effects: inout [TilingEffect]) {
    effects.append(.cancelAllAnimations)
    dwindleAttempts.removeAll()
  }

  /// Forgets the dwindle attempts of `ids` so their next plan is applied again.
  package mutating func retryDwindle(
    _ ids: some Sequence<TilingLayoutID>,
    effects: inout [TilingEffect]
  ) {
    for id in ids {
      dwindleAttempts.removeValue(forKey: id)
      effects.append(.cancelAnimations(Set(layouts[id]?.tree?.windowIDs ?? [])))
    }
  }

  private mutating func applyDwindle(
    _ id: TilingLayoutID,
    frames: [CGWindowID: CGRect],
    effects: inout [TilingEffect]
  ) {
    guard let context = dwindleContext(id), !frames.isEmpty else { return }
    if dwindleAttempts[id]?.context == context { return }
    let number = startDwindleAttempt(id, context: context)
    effects.append(.applyDwindleFrames(id, attempt: number, frames))
  }

  @discardableResult
  private mutating func startDwindleAttempt(_ id: TilingLayoutID, context: DwindleContext) -> Int {
    let number = nextDwindleAttemptNumber
    nextDwindleAttemptNumber += 1
    dwindleAttempts[id] = DwindleAttempt(number: number, context: context)
    return number
  }

  private static func unsatisfiedDwindleLog(_ id: TilingLayoutID) -> TilingEffect {
    .log("dwindle layout unsatisfied space=\(id.spaceID)", level: .warn)
  }

  @discardableResult
  private mutating func updateLayouts(
    for spaceID: UInt64,
    reflowing selection: LayoutSelection?,
    effects: inout [TilingEffect],
    _ update: (inout TilingLayoutState) -> Void
  ) -> Bool {
    let layoutIDs = layoutIDs(for: spaceID)
    guard !layoutIDs.isEmpty else { return false }

    retryDwindle(layoutIDs, effects: &effects)
    for layoutID in layoutIDs {
      guard var state = layouts[layoutID] else { continue }
      update(&state)
      layouts[layoutID] = state
    }
    if let selection {
      applyPlans(for: layoutIDs, matching: selection, effects: &effects)
    }
    return true
  }

  private mutating func updateAllLayouts(
    reflowing selection: LayoutSelection?,
    effects: inout [TilingEffect],
    _ update: (inout TilingLayoutState) -> Void
  ) {
    retryDwindle(Array(layouts.keys), effects: &effects)
    update(&defaults)
    layouts = layouts.mapValues { currentState in
      var state = currentState
      update(&state)
      return state
    }
    if let selection, let topology {
      applyPlans(for: topology.visibleLayoutIDs.sorted(), matching: selection, effects: &effects)
    }
  }

  /// Float layouts change which windows are tiled, so they reconcile; others only reflow.
  private mutating func applyLayoutSelection(
    _ selection: LayoutSelection,
    effects: inout [TilingEffect],
    reflow: (inout TilingModel, inout [TilingEffect]) -> Void
  ) {
    if selection == .float {
      requestReconcile(then: nil, effects: &effects)
    } else {
      reflow(&self, &effects)
    }
  }

  private mutating func applyPlans(
    for layoutIDs: some Sequence<TilingLayoutID>,
    matching selection: LayoutSelection,
    effects: inout [TilingEffect]
  ) {
    applyPlans(for: layoutIDs.filter { layouts[$0]?.selection == selection }, effects: &effects)
  }
}
