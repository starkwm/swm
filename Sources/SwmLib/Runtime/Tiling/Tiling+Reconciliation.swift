import CoreGraphics
import SwmCore

extension Tiling {
  /// Reads the windows and Spaces, applies rule placements, and fits the layouts to them.
  func reconcile() {
    var snapshot = snapshot()
    guard let topology = snapshot.topology else {
      update { $0.suspendTopology(effects: &$1) }
      return
    }
    let start = model.beginReconcile(windows: snapshot.windows, topology: topology)
    let placedWindowIDs = applyRulePlacements(start.actions, snapshot: snapshot)
    if !placedWindowIDs.isEmpty {
      snapshot = self.snapshot()
    }
    guard let topology = snapshot.topology else {
      update { $0.suspendTopology(effects: &$1) }
      return
    }
    update {
      $0.reconcile(
        start,
        windows: snapshot.windows,
        topology: topology,
        placedWindowIDs: placedWindowIDs,
        movingWindowIDs: Set(ruleSpaceMoveTasks.keys),
        effects: &$1
      )
    }
    let liveIDs = Set(snapshot.windows.map(\.id))
    assert(
      invariantViolations(liveWindowIDs: liveIDs).isEmpty,
      "tiling invariants violated: \(invariantViolations(liveWindowIDs: liveIDs))"
    )
  }

  func windowDidFocus(_ windowID: CGWindowID) {
    model.windowDidFocus(windowID)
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
    update { $0.windowFrameDidChange(windowID, effects: &$1) }
  }

  func updateMembershipPolling() {
    guard model.needsMembershipPolling else {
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
    guard let changedWindowIDs = model.membershipChanges(windowSpaceMembership()) else {
      retryUnavailableFacts()
      return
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
    let dueWindowIDs = model.dueFactRetryWindowIDs()
    guard !dueWindowIDs.isEmpty else { return }

    let recoveredWindowIDs = dueWindowIDs.subtracting(unavailableFacts(dueWindowIDs))
    guard !recoveredWindowIDs.isEmpty else { return }

    for windowID in recoveredWindowIDs.sorted() {
      log("window accessibility facts available id: \(windowID)")
    }
    reconcileAndReflowVisibleSpaces()
  }
}
