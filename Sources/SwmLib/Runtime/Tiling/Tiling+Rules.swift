import CoreGraphics
import SwmCore

extension Tiling {
  func windowTitleDidChange(_ windowID: CGWindowID) {
    guard model.rules.contains(where: \.filtersTitle) else { return }
    guard let identity = ruleIdentity(windowID) else { return }
    send(.windowTitleChanged(windowID, identity))
  }

  func waitForRuleSpaceMoves() async {
    while let task = ruleSpaceMoveTasks.values.first {
      await task.value
    }
  }

  func startRuleSpaceMove(_ windowID: CGWindowID, to index: Int) {
    ruleSpaceMoveTasks[windowID] = Task { [weak self, ruleSpaceMove] in
      do {
        try await ruleSpaceMove(windowID, index)
      } catch {
        if !(error is CancellationError) {
          log("rule space move failed for window \(windowID): \(error)", level: .warn)
        }
      }
      guard let self, !Task.isCancelled else { return }
      ruleSpaceMoveTasks.removeValue(forKey: windowID)
      cancelScheduledReconcile()
      send(.spaceMoveFinished(windowID))
    }
  }
}
