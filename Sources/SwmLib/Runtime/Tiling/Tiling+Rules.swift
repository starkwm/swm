import CoreGraphics
import SwmCore

extension Tiling {
  func addRule(_ rule: WindowRule) throws {
    try model.rules.appendUniquelyLabeled(rule)
    reconcileAndReflowVisibleSpaces()
  }

  func removeRule(selector: String) throws {
    try model.rules.remove(selector: selector)
    reconcileAndReflowVisibleSpaces()
  }

  func removeAllRules() {
    replaceRules([])
  }

  func replaceRules(_ rules: [WindowRule]) {
    model.rules = rules
    reconcileAndReflowVisibleSpaces()
  }

  func windowTitleDidChange(_ windowID: CGWindowID) {
    guard model.rules.contains(where: \.filtersTitle) else { return }
    guard let identity = ruleIdentity(windowID) else { return }
    guard model.titleChangeAltersRules(for: identity, windowID: windowID) else { return }
    scheduleReconcileAndReflow()
  }

  func waitForRuleSpaceMoves() async {
    while let task = ruleSpaceMoveTasks.values.first {
      await task.value
    }
  }

  /// Applies rule placements and returns the windows they moved, whose layouts need reading
  /// again.
  func applyRulePlacements(
    _ actions: [CGWindowID: WindowRuleActions],
    snapshot: TilingReconciliationSnapshot
  ) -> Set<CGWindowID> {
    guard let topology = snapshot.topology else { return [] }
    let placements = actions.values.map(\.placement)
    let context = RulePlacementContext(
      interactingWindowIDs: Set(snapshot.windows.map(\.id).filter(isInteractingWithWindow)),
      movingWindowIDs: Set(ruleSpaceMoveTasks.keys),
      spaceIDs: placements.contains { $0.space != nil } ? ruleSpaceIDs() : [],
      displayIDs: placements.contains { $0.display != nil } ? ruleDisplayIDs() : []
    )
    update {
      $0.applyRulePlacements(
        actions,
        windows: snapshot.windows,
        topology: topology,
        context: context,
        effects: &$1
      )
    }
    return model.takeRuleMovedWindowIDs()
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
      guard let self else { return }
      ruleSpaceMoveTasks.removeValue(forKey: windowID)
      if !Task.isCancelled { reconcileAndReflowVisibleSpaces() }
    }
  }
}
