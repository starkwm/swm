import CoreGraphics

/// Everything tiling knows about one window.
///
/// A record lives only as long as its window: reconcile drops the records of closed windows.
package struct WindowRecord: Equatable {
  /// The layout whose tree holds the window.
  package var layoutID: TilingLayoutID?

  /// The layout a window that cannot be resized floats over, for cycling focus in float layouts.
  package var fixedSizeLayoutID: TilingLayoutID?

  /// How the last reconcile treated the window.
  package var disposition: WindowDisposition?

  /// The user's float or tile choice, which wins over rules. `nil` when the user made none.
  package var manualFloating: Bool?

  /// Whether the window floats over its layout, by the user's choice or a rule.
  package var floatingOverride = false

  /// The smallest size the window accepted, learned from frames it refused.
  package var minimumSize: CGSize?

  /// The rule placement already applied, so a rule moves the window only once.
  package var appliedPlacement: WindowRulePlacement?

  /// Whether a rule placement moved the window since reconcile last read its layout.
  package var ruleMoved = false

  /// What the rules ask of the window.
  package var ruleActions: WindowRuleActions?

  /// Whether Accessibility could not report the facts tiling needs.
  package var factsUnavailable = false

  package init() {}
}
