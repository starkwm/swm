import CoreGraphics
import SwmCore

extension Tiling {
  func reconcile() {
    var snapshot = snapshot()
    guard snapshot.topology != nil else {
      suspendTopology()
      return
    }
    if let activeSpaceID = snapshot.topology?.activeSpaceID, model.activeSpace.current == nil {
      model.activeSpace.update(to: activeSpaceID)
    }
    var windows = snapshot.windows.sorted { $0.id < $1.id }
    var liveIDs = Set(windows.map(\.id))
    let previousFloatingIDs = model.floatingOverrideWindowIDs
    let actions = Dictionary(
      uniqueKeysWithValues: windows.map {
        ($0.id, WindowRuleActions.resolve(model.rules, for: $0))
      }
    )
    model.set(\.ruleActions, to: actions)
    model.set(
      \.floatingOverride,
      for: Set(
        windows.filter {
          model.windows[$0.id]?.manualFloating ?? (actions[$0.id]?.manage == false)
        }.map(\.id)
      )
    )
    let placedWindowIDs = applyRulePlacements(actions, snapshot: snapshot)
    if !placedWindowIDs.isEmpty {
      snapshot = self.snapshot()
      windows = snapshot.windows.sorted { $0.id < $1.id }
      liveIDs = Set(windows.map(\.id))
    }
    guard let topology = snapshot.topology else {
      suspendTopology()
      return
    }
    for windowID in placedWindowIDs { model.windows[windowID]?.layoutID = nil }
    model.spaceSettings.retain(for: Set(topology.spacesByID.keys))
    let availableLayoutIDs = topology.layoutIDs
    let previousLayoutsByID = model.layouts
    let resolvedSpaceIDs = Set(availableLayoutIDs.map(\.spaceID))
    let unresolvedSpaceIDs = Set(
      topology.spacesByID.values
        .filter { $0.type == .normal && !resolvedSpaceIDs.contains($0.id) }
        .map(\.id)
    )
    let retainedLayoutIDs = availableLayoutIDs.union(
      previousLayoutsByID.keys.filter { unresolvedSpaceIDs.contains($0.spaceID) }
    )

    model.layouts = model.layouts.filter { retainedLayoutIDs.contains($0.key) }
    for layoutID in availableLayoutIDs where model.layouts[layoutID] == nil {
      model.layouts[layoutID] = initialState(
        for: layoutID,
        previousLayoutsByID: previousLayoutsByID
      )
    }

    var retainedWindowIDsByLayoutID = [TilingLayoutID: Set<CGWindowID>]()
    var omittedWindowIDsByLayoutID = [TilingLayoutID: Set<CGWindowID>]()
    var newLayoutIDByWindowID = [CGWindowID: TilingLayoutID]()
    var fixedSizeLayoutIDByWindowID = [CGWindowID: TilingLayoutID]()
    var dispositionByWindowID = [CGWindowID: WindowDisposition]()

    for window in windows {
      if ruleSpaceMoveTasks[window.id] != nil {
        if let layoutID = model.layoutID(of: window.id), retainedLayoutIDs.contains(layoutID) {
          retainedWindowIDsByLayoutID[layoutID, default: []].insert(window.id)
          omittedWindowIDsByLayoutID[layoutID, default: []].insert(window.id)
          newLayoutIDByWindowID[window.id] = layoutID
        }
        continue
      }
      let disposition = WindowEligibilityPolicy.disposition(
        for: window,
        topology: topology,
        allowsDialogTiling: actions[window.id]?.manage == true
      )
      dispositionByWindowID[window.id] =
        disposition == .tiled && window.isMinimized ? .excluded(.minimized) : disposition
      let placement: (layoutID: TilingLayoutID, isOmitted: Bool)

      switch disposition {
      case .floating(.notResizable), .floating(.dialog):
        if !window.isMinimized,
          let layoutID = topology.layoutID(for: window.id, on: window.displayID)
        {
          fixedSizeLayoutIDByWindowID[window.id] = layoutID
        }
        continue

      case .tiled:
        if let layoutID = topology.layoutID(for: window.id, on: window.displayID) {
          placement = (layoutID, window.isMinimized)
        } else if let layoutID = model.layoutID(of: window.id),
          retainedLayoutIDs.contains(layoutID)
        {
          placement = (layoutID, true)
        } else {
          continue
        }

      case .excluded(.nativeFullscreen), .pending:
        guard
          let layoutID = model.layoutID(of: window.id),
          retainedLayoutIDs.contains(layoutID)
        else {
          continue
        }
        placement = (layoutID, true)

      case .floating, .excluded:
        continue
      }

      retainedWindowIDsByLayoutID[placement.layoutID, default: []].insert(window.id)
      if placement.isOmitted {
        omittedWindowIDsByLayoutID[placement.layoutID, default: []].insert(window.id)
      }
      newLayoutIDByWindowID[window.id] = placement.layoutID
    }

    model.set(\.disposition, to: dispositionByWindowID)
    model.set(\.fixedSizeLayoutID, to: fixedSizeLayoutIDByWindowID)

    let floatingIDs = model.floatingOverrideWindowIDs
    for layoutID in retainedLayoutIDs {
      guard var state = model.layouts[layoutID] else { continue }
      let desiredWindowIDs = retainedWindowIDsByLayoutID[layoutID] ?? []

      let retainedWindowIDs = Set(state.tree?.windowIDs ?? [])
      let removedWindowIDs = retainedWindowIDs.subtracting(desiredWindowIDs)
      if !removedWindowIDs.isEmpty {
        state.tree = state.tree?.removing(removedWindowIDs)
      }

      if let focusedWindowID = state.focusedWindowID,
        !desiredWindowIDs.contains(focusedWindowID)
          || floatingIDs.contains(focusedWindowID)
      {
        state.focusedWindowID = nil
      }

      var insertionAnchor = state.focusedWindowID
      for windowID in desiredWindowIDs.sorted() where !retainedWindowIDs.contains(windowID) {
        if var tree = state.tree {
          tree.insert(windowID, beside: insertionAnchor, ratio: state.splitRatio)
          state.tree = tree
        } else {
          state.tree = .leaf(windowID)
        }
        insertionAnchor = windowID
      }

      state.omittedWindowIDs = omittedWindowIDsByLayoutID[layoutID] ?? []
      model.layouts[layoutID] = state
    }

    let previousLayoutIDByWindowID = model.windows.compactMapValues(\.layoutID)
    if let previous = model.topology,
      previous.displaysByID != topology.displaysByID
        || previous.visibleSpaceIDByDisplayID != topology.visibleSpaceIDByDisplayID
        || previous.spacesByID != topology.spacesByID
    {
      frameReconciler?.cancelAnimations()
    } else {
      let changedIDs = Set(previousLayoutIDByWindowID.keys).union(newLayoutIDByWindowID.keys)
        .union(liveIDs).union(model.topology?.spaceIDsByWindowID.keys.map { $0 } ?? [])
        .filter {
          previousLayoutIDByWindowID[$0] != newLayoutIDByWindowID[$0]
            || model.topology?.spaceIDsByWindowID[$0] != topology.spaceIDsByWindowID[$0]
            || !liveIDs.contains($0)
            || previousFloatingIDs.contains($0) != floatingIDs.contains($0)
        }
      frameReconciler?.cancelAnimations(for: changedIDs)
    }
    let omittedIDs = Set(model.layouts.values.flatMap(\.omittedWindowIDs))
      .union(windows.filter(\.isMinimized).map(\.id))
    frameReconciler?.retainWindows(liveIDs.subtracting(omittedIDs))
    model.topology = topology
    model.set(\.layoutID, to: newLayoutIDByWindowID)
    if let windowID = model.pendingFocusedWindowID {
      model.pendingFocusedWindowID = nil
      if liveIDs.contains(windowID) {
        windowDidFocus(windowID)
      }
    }
    for (id, attempt) in model.dwindleAttempts where dwindleContext(id) != attempt.context {
      frameReconciler?.cancelAnimations(for: attempt.context.tree?.windowIDs ?? [])
      model.dwindleAttempts.removeValue(forKey: id)
    }
    let unavailableIDs = Set(windows.filter(\.hasUnavailableFacts).map(\.id))
    if unavailableIDs != model.unavailableFactWindowIDs {
      model.set(\.factsUnavailable, for: unavailableIDs)
      model.factRetry = FactRetryState()
    }
    model.retainWindows(liveIDs)
    updateMembershipPolling()
    assert(
      invariantViolations(liveWindowIDs: liveIDs).isEmpty,
      "tiling invariants violated: \(invariantViolations(liveWindowIDs: liveIDs))"
    )
  }

  func windowDidFocus(_ windowID: CGWindowID) {
    model.pendingFocusedWindowID = nil
    guard !model.isFloatingOverride(windowID) else { return }
    guard let layoutID = model.layoutID(of: windowID) else {
      model.pendingFocusedWindowID = windowID
      return
    }
    model.layouts[layoutID]?.focusedWindowID = windowID
  }

  func reconcileAndReflowVisibleSpaces() {
    scheduledReconcile?.cancel()
    scheduledReconcile = nil
    reconcile()
    reflowVisibleSpaces()
  }

  func scheduleReconcileAndReflow() {
    guard scheduledReconcile == nil else { return }
    scheduledReconcile = Task { @MainActor [weak self] in
      guard !Task.isCancelled, let self else { return }
      scheduledReconcile = nil
      reconcileAndReflowVisibleSpaces()
    }
  }

  func waitForScheduledReconcile() async {
    await scheduledReconcile?.value
  }

  func windowFrameDidChange(_ windowID: CGWindowID) {
    if frameReconciler?.shouldSuppressNotification(for: windowID) == true {
      return
    }
    guard !model.isFloatingOverride(windowID) else { return }
    if let id = model.layoutID(of: windowID), model.dwindleAttempts[id]?.verified == true {
      model.dwindleAttempts.removeValue(forKey: id)
    }
    scheduleReconcileAndReflow()
  }

  func updateMembershipPolling() {
    guard
      model.defaults.selection != .float
        || model.layouts.values.contains(where: { $0.selection != .float })
    else {
      membershipPollingTask?.cancel()
      membershipPollingTask = nil
      return
    }
    guard membershipPollingTask == nil else { return }

    membershipPollingTask = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: .milliseconds(250))
        } catch {
          return
        }

        self?.reflowIfMembershipChanged()
      }
    }
  }

  private func reflowIfMembershipChanged() {
    let membership = windowSpaceMembership()
    let previousMembership = model.topology?.spaceIDsByWindowID ?? [:]
    guard model.topology == nil || membership != previousMembership else {
      retryUnavailableFacts()
      return
    }

    let changedWindowIDs = Set(membership.keys).union(previousMembership.keys).filter {
      membership[$0] != previousMembership[$0]
    }
    for windowID in changedWindowIDs.sorted() {
      if let window = windows?.window(by: windowID) {
        log("window space membership changed \(window)")
      } else {
        log("window space membership changed id: \(windowID)")
      }
    }

    reconcileAndReflowVisibleSpaces()
  }

  private func retryUnavailableFacts() {
    let unavailableIDs = model.unavailableFactWindowIDs
    guard !unavailableIDs.isEmpty else { return }
    model.factRetry.countdown -= 1
    guard model.factRetry.countdown <= 0 else { return }

    model.factRetry.interval = min(model.factRetry.interval * 2, FactRetryState.maximumInterval)
    model.factRetry.countdown = model.factRetry.interval
    let recoveredWindowIDs = unavailableIDs.subtracting(unavailableFacts(unavailableIDs))
    guard !recoveredWindowIDs.isEmpty else { return }

    for windowID in recoveredWindowIDs.sorted() {
      log("window accessibility facts available id: \(windowID)")
    }
    reconcileAndReflowVisibleSpaces()
  }

  private func suspendTopology() {
    frameReconciler?.cancelAnimations()
    model.topology = nil
    model.dwindleAttempts.removeAll()
    updateMembershipPolling()
  }

  private func initialState(
    for layoutID: TilingLayoutID,
    previousLayoutsByID: [TilingLayoutID: TilingLayoutState]
  ) -> TilingLayoutState {
    var state =
      previousLayoutsByID
      .filter { $0.key.spaceID == layoutID.spaceID }
      .min { $0.key.displayID < $1.key.displayID }?
      .value ?? model.defaults
    state.tree = nil
    state.omittedWindowIDs = []
    state.focusedWindowID = nil
    return state
  }
}
