import CoreGraphics

/// The effects an input asks for, and what a command did.
package struct TilingUpdate: Equatable {
  package var effects = [TilingEffect]()
  package var result = TilingResult.done

  package init(effects: [TilingEffect] = [], result: TilingResult = .done) {
    self.effects = effects
    self.result = result
  }
}

extension TilingModel {
  /// Applies an input and returns the effects to run, in order.
  package mutating func update(_ input: TilingInput) -> TilingUpdate {
    var effects = [TilingEffect]()
    var result = TilingResult.done
    switch input {
    case .command(let command):
      result = perform(command, effects: &effects)
    case .snapshot(let snapshot):
      receive(snapshot, effects: &effects)
    case .placementFinished(let placement, let windowID, let placementResult):
      placementFinished(placement, for: windowID, result: placementResult, effects: &effects)
    case .dwindleFramesDelivered(let id, let attempt, let results):
      dwindleFramesDelivered(id, attempt: attempt, results: results, effects: &effects)
    case .frameRefused(let windowID, let target, let actual):
      recordRefusedFrame(for: windowID, target: target, actual: actual, effects: &effects)
    case .interactionEnded:
      retryDwindle(Array(layouts.keys), effects: &effects)
      requestReconcile(then: .reflowVisibleSpaces, effects: &effects)
    case .windowFocused(let windowID):
      windowDidFocus(windowID)
    case .windowFrameChanged(let windowID):
      windowFrameDidChange(windowID, effects: &effects)
    case .windowTitleChanged(let windowID, let identity):
      if titleChangeAltersRules(for: identity, windowID: windowID) {
        scheduleReconcile(effects: &effects)
      }
    case .spaceMoveFinished(let windowID):
      movingWindowIDs.remove(windowID)
      requestReconcile(then: .reflowVisibleSpaces, effects: &effects)
    case .timerFired(let timer):
      timerFired(timer, effects: &effects)
    case .membershipRead(let membership):
      membershipRead(membership, effects: &effects)
    case .factsRead(let stillUnavailable, let checked):
      let recovered = checked.subtracting(stillUnavailable)
      if !recovered.isEmpty {
        for windowID in recovered.sorted() {
          effects.append(
            .log("window accessibility facts available id: \(windowID)", level: .debug))
        }
        requestReconcile(then: .reflowVisibleSpaces, effects: &effects)
      }
    case .activeSpaceChanged(let spaceID):
      activeSpace.update(to: spaceID)
    case .activeSpaceUnavailable:
      activeSpace.invalidate()
    }
    syncMembershipPolling(effects: &effects)
    return TilingUpdate(effects: effects, result: result)
  }

  /// Reconciles and reflows on the next run-loop turn, coalescing repeated requests.
  package mutating func scheduleReconcile(effects: inout [TilingEffect]) {
    guard scheduledTimers.insert(.reconcile).inserted else { return }
    effects.append(.schedule(.reconcile, after: .zero))
  }

  private mutating func cancel(_ timer: TilingTimer, effects: inout [TilingEffect]) {
    guard scheduledTimers.remove(timer) != nil else { return }
    effects.append(.cancel(timer))
  }

  private mutating func timerFired(_ timer: TilingTimer, effects: inout [TilingEffect]) {
    guard scheduledTimers.remove(timer) != nil else { return }
    switch timer {
    case .reconcile:
      requestReconcile(then: .reflowVisibleSpaces, effects: &effects)
    case .membershipPoll:
      effects.append(.readMembership)
    }
  }

  /// Polls membership while a layout other than float is in use.
  private mutating func syncMembershipPolling(effects: inout [TilingEffect]) {
    if needsMembershipPolling {
      guard scheduledTimers.insert(.membershipPoll).inserted else { return }
      effects.append(.schedule(.membershipPoll, after: .milliseconds(250)))
    } else {
      cancel(.membershipPoll, effects: &effects)
    }
  }

  /// Reconciles when a window changed Spaces, and otherwise retries windows whose
  /// Accessibility facts were unavailable when that is due.
  private mutating func membershipRead(
    _ membership: [CGWindowID: Set<UInt64>],
    effects: inout [TilingEffect]
  ) {
    guard let changedWindowIDs = membershipChanges(membership) else {
      let dueWindowIDs = dueFactRetryWindowIDs()
      if !dueWindowIDs.isEmpty { effects.append(.readFacts(dueWindowIDs)) }
      return
    }
    for windowID in changedWindowIDs.sorted() {
      effects.append(.logWindow("window space membership changed", windowID))
    }
    requestReconcile(then: .reflowVisibleSpaces, effects: &effects)
  }

  /// Asks for a snapshot to reconcile against, then `followUp` once the reconcile finishes. A
  /// request while a reconcile is pending joins it.
  package mutating func requestReconcile(
    then followUp: ReconcileFollowUp?,
    effects: inout [TilingEffect]
  ) {
    if followUp == .reflowVisibleSpaces { cancel(.reconcile, effects: &effects) }
    if pendingReconcile == nil {
      pendingReconcile = PendingReconcile()
      effects.append(snapshotRequest)
    }
    if let followUp, pendingReconcile?.followUps.contains(followUp) == false {
      pendingReconcile?.followUps.append(followUp)
    }
  }

  private var snapshotRequest: TilingEffect {
    var targets = RuleTargets()
    if rules.contains(where: { $0.space != nil }) { targets.insert(.spaces) }
    if rules.contains(where: { $0.display != nil }) { targets.insert(.displays) }
    return .readSnapshot(ruleTargets: targets)
  }

  private mutating func perform(
    _ command: TilingCommand,
    effects: inout [TilingEffect]
  ) -> TilingResult {
    func done(_ changed: Bool) -> TilingResult { changed ? .done : .ignored }

    switch command {
    case .setLayout(let selection, let spaceID?):
      return done(setLayout(selection, for: spaceID, effects: &effects))
    case .setLayout(let selection, nil):
      setLayoutForSpaces(selection, effects: &effects)
    case .changeMasterRatio(let change, let spaceID?):
      return done(changeMasterRatio(change, for: spaceID, effects: &effects))
    case .changeMasterRatio(let change, nil):
      changeMasterRatioForAllSpaces(change, effects: &effects)
    case .setMasterPlacement(let placement, let spaceID?):
      return done(setMasterPlacement(placement, for: spaceID, effects: &effects))
    case .setMasterPlacement(let placement, nil):
      setMasterPlacementForAllSpaces(placement, effects: &effects)
    case .cycleMasterPlacement(let direction, let spaceID):
      return cycleMasterPlacement(direction, for: spaceID, effects: &effects)
        .map(TilingResult.masterPlacement) ?? .ignored
    case .changeSplitRatio(let change, let spaceID?):
      return done(changeSplitRatio(change, for: spaceID, effects: &effects))
    case .changeSplitRatio(let change, nil):
      changeSplitRatioForAllSpaces(change, effects: &effects)
    case .setSplitDirectionPreservation(let enabled, let spaceID?):
      return done(setSplitDirectionPreservation(enabled, for: spaceID, effects: &effects))
    case .setSplitDirectionPreservation(let enabled, nil):
      setSplitDirectionPreservationForAllSpaces(enabled, effects: &effects)
    case .restoreLayoutSettings(let defaults, let byLayoutID):
      return done(
        restoreLayoutSettings(defaults: defaults, byLayoutID: byLayoutID, effects: &effects))
    case .reflow(let spaceID?):
      reflow(spaceID: spaceID, effects: &effects)
    case .reflow(nil):
      reflowVisibleSpaces(effects: &effects)
    case .swapWindow(let windowID, let direction, let floatingFrames):
      return done(
        swapWindow(windowID, in: direction, floatingFrames: floatingFrames, effects: &effects)
      )
    case .swapWindowInOrder(let windowID, let direction):
      return done(swapWindowInOrder(windowID, in: direction, effects: &effects))
    case .swapWindowWithMaster(let windowID):
      return done(swapWindowWithMaster(windowID, effects: &effects))
    case .setWindowLayout(let selection, let windowID):
      guard let layoutID = setWindowLayout(selection, for: windowID, effects: &effects) else {
        return .ignored
      }
      requestReconcile(then: .reflowLayouts(of: windowID, from: layoutID), effects: &effects)
    case .changeDwindleSplitRatio(let change, let windowID):
      return changeDwindleSplitRatio(change, for: windowID, effects: &effects)
        .map(TilingResult.splitRatio) ?? .ignored
    case .toggleDwindleSplit(let windowID):
      return done(toggleDwindleSplit(for: windowID, effects: &effects))
    case .swapDwindleSplit(let windowID):
      return done(swapDwindleSplit(for: windowID, effects: &effects))
    case .setGap(let gap, let spaceID?):
      spaceSettings.setGap(gap, for: spaceID)
      reflow(spaceID: spaceID, effects: &effects)
    case .setGap(let gap, nil):
      spaceSettings.updateAll { $0.gap = max(0, gap) }
      reflowVisibleSpaces(effects: &effects)
    case .setPadding(let padding, let sides, let spaceID?):
      var updated = spaceSettings.settings(for: spaceID).padding
      for side in sides { updated[side] = padding[side] }
      spaceSettings.setPadding(updated, for: spaceID)
      reflow(spaceID: spaceID, effects: &effects)
    case .setPadding(let padding, let sides, nil):
      spaceSettings.updateAll { settings in
        for side in sides { settings.padding[side] = padding[side] }
      }
      reflowVisibleSpaces(effects: &effects)
    case .restoreSpaceSettings(let snapshot):
      guard spaceSettings.snapshot() != snapshot else { return .ignored }
      spaceSettings.restore(snapshot)
    case .setRules(let newRules):
      rules = newRules
      requestReconcile(then: .reflowVisibleSpaces, effects: &effects)
    case .reconcile(let reflow):
      requestReconcile(then: reflow ? .reflowVisibleSpaces : nil, effects: &effects)
    case .cancelAnimations:
      cancelAllAnimations(effects: &effects)
    }
    return .done
  }

  /// Takes a snapshot through the reconcile: rule placements first, then the layouts.
  private mutating func receive(_ snapshot: TilingSnapshot, effects: inout [TilingEffect]) {
    let stage = pendingReconcile?.stage ?? .awaitingSnapshot
    guard let topology = snapshot.topology else {
      _ = takeRuleMovedWindowIDs()
      suspendTopology(effects: &effects)
      finishReconcile(effects: &effects)
      return
    }
    switch stage {
    case .awaitingSnapshot:
      let start = beginReconcile(windows: snapshot.windows, topology: topology)
      var placements = [TilingEffect]()
      applyRulePlacements(
        start.actions,
        windows: snapshot.windows,
        topology: topology,
        context: snapshot.placementContext,
        effects: &placements
      )
      let remaining = placements.filter {
        if case .placeWindow = $0 { true } else { false }
      }.count
      guard remaining > 0 else {
        effects += placements
        finishReconcile(start, snapshot: snapshot, topology: topology, effects: &effects)
        return
      }
      if pendingReconcile == nil { pendingReconcile = PendingReconcile() }
      pendingReconcile?.stage = .placing(start, snapshot: snapshot, remaining: remaining)
      effects += placements
    case .awaitingRefresh(let start):
      finishReconcile(start, snapshot: snapshot, topology: topology, effects: &effects)
    case .placing:
      // A snapshot that arrives mid-placement answers nothing; the placements finish the reconcile.
      break
    }
  }

  private mutating func placementFinished(
    _ placement: WindowRulePlacement,
    for windowID: CGWindowID,
    result: WindowRulePlacementResult,
    effects: inout [TilingEffect]
  ) {
    finishRulePlacement(placement, for: windowID, result: result)
    guard case .placing(let start, let snapshot, let remaining)? = pendingReconcile?.stage else {
      return
    }
    guard remaining <= 1 else {
      pendingReconcile?.stage = .placing(start, snapshot: snapshot, remaining: remaining - 1)
      return
    }
    if windows.values.contains(where: \.ruleMoved) {
      pendingReconcile?.stage = .awaitingRefresh(start)
      effects.append(snapshotRequest)
    } else if let topology = snapshot.topology {
      finishReconcile(start, snapshot: snapshot, topology: topology, effects: &effects)
    }
  }

  private mutating func finishReconcile(
    _ start: ReconcileStart,
    snapshot: TilingSnapshot,
    topology: SpaceTopology,
    effects: inout [TilingEffect]
  ) {
    reconcile(
      start,
      windows: snapshot.windows,
      topology: topology,
      placedWindowIDs: takeRuleMovedWindowIDs(),
      effects: &effects
    )
    effects.append(.reconciled(liveWindowIDs: Set(snapshot.windows.map(\.id))))
    finishReconcile(effects: &effects)
  }

  /// Ends the pending reconcile and runs what was waiting for it.
  private mutating func finishReconcile(effects: inout [TilingEffect]) {
    let followUps = pendingReconcile?.followUps ?? []
    pendingReconcile = nil
    for followUp in followUps {
      switch followUp {
      case .reflowVisibleSpaces:
        reflowVisibleSpaces(effects: &effects)
      case .reflowLayouts(let windowID, let layoutID):
        let layoutIDs = Set([layoutID, self.layoutID(of: windowID)].compactMap { $0 })
        applyPlans(for: layoutIDs.sorted(), effects: &effects)
      }
    }
  }
}
