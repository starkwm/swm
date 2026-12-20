import CoreGraphics
import SwmCore

extension Tiling {
  func windowTitleDidChange(_ windowID: CGWindowID) {
    guard model.rules.contains(where: \.filtersTitle) else { return }
    guard let identity = platform.windows.ruleIdentity(for: windowID) else { return }
    send(.windowTitleChanged(windowID, identity))
  }

  func waitForRuleSpaceMoves() async {
    while let task = ruleSpaceMoveTasks.values.first {
      await task.value
    }
  }

  func startRuleSpaceMove(_ windowID: CGWindowID, to index: Int) {
    let windows = platform.windows
    ruleSpaceMoveTasks[windowID] = Task { [weak self] in
      do {
        try await windows.moveToSpace(windowID, index: index)
      } catch {
        if !(error is CancellationError) {
          log("rule space move failed for window \(windowID): \(error)", level: .warn)
        }
      }
      guard let self, !Task.isCancelled else { return }
      ruleSpaceMoveTasks.removeValue(forKey: windowID)
      send(.spaceMoveFinished(windowID))
    }
  }
}
