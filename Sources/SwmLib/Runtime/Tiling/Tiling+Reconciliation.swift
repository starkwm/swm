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
    send(.reconcile(reflow: true))
  }

  /// Sends `.timerFired(timer)` after `delay`, replacing a pending firing of the same timer.
  func schedule(_ timer: TilingTimer, after delay: Duration) {
    timers[timer]?.cancel()
    timers[timer] = Task { @MainActor [weak self] in
      if delay > .zero {
        do {
          try await Task.sleep(for: delay)
        } catch {
          return
        }
      }
      guard !Task.isCancelled, let self else { return }
      timers[timer] = nil
      send(.timerFired(timer))
    }
  }

  func waitForScheduledReconcile() async {
    await timers[.reconcile]?.value
  }

  func windowFrameDidChange(_ windowID: CGWindowID) {
    if frameReconciler?.shouldSuppressNotification(for: windowID) == true {
      return
    }
    send(.windowFrameChanged(windowID))
  }
}
