package struct WindowRuleActions: Equatable {
  package static func resolve(_ rules: [WindowRule], for window: some WindowRuleSubject) -> Self {
    var result = Self()
    for rule in rules where rule.matches(window) {
      if let manage = rule.manage { result.manage = manage }
      if let grid = rule.grid { result.placement.grid = grid }
      if let display = rule.display {
        result.placement.display = display
        result.placement.space = nil
      }
      if let space = rule.space {
        result.placement.space = space
        result.placement.display = nil
      }
    }
    return result
  }

  package var manage: Bool?
  package var placement = WindowRulePlacement()
}

package struct WindowRulePlacement: Equatable {
  package var grid: WindowGrid?
  package var display: RuleDisplayTarget?
  package var space: Int?

  package init(grid: WindowGrid? = nil, display: RuleDisplayTarget? = nil, space: Int? = nil) {
    self.grid = grid
    self.display = display
    self.space = space
  }

  package var isEmpty: Bool { grid == nil && display == nil && space == nil }
}

package enum WindowRulePlacementResult {
  case applied
  case deferred
  case failed
}
