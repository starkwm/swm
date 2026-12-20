import CoreGraphics
import SwmCore

extension Tiling {
  /// Reads the windows and Spaces, applies rule placements, and fits the layouts to them.
  func reconcile() {
    send(.reconcile(reflow: false))
  }

  func windowDidFocus(_ windowID: CGWindowID) {
    send(.windowFocused(windowID))
  }

  func reconcileAndReflowVisibleSpaces() {
    cancelScheduledReconcile()
    send(.reconcile(reflow: true))
  }

  func cancelScheduledReconcile() {
    scheduledReconcile?.cancel()
    scheduledReconcile = nil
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
    send(.windowFrameChanged(windowID))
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
