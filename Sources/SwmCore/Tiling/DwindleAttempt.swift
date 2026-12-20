import CoreGraphics

/// The inputs a dwindle layout was computed from. A layout needs recomputing when they change.
package struct DwindleContext: Equatable {
  package let tree: TilingTree?
  package let bounds: CGRect
  package let settings: SpaceSettings
  package let minimumSizes: [CGWindowID: CGSize]

  package init(
    tree: TilingTree?,
    bounds: CGRect,
    settings: SpaceSettings,
    minimumSizes: [CGWindowID: CGSize]
  ) {
    self.tree = tree
    self.bounds = bounds
    self.settings = settings
    self.minimumSizes = minimumSizes
  }
}

/// One application of a dwindle layout's frames, tracked until the windows report back.
package struct DwindleAttempt: Equatable, Sendable {
  /// Tells this attempt apart from a later one for the same layout and context.
  package let number: Int
  package let context: DwindleContext
  package var verified = false
  package var isPending = true
  package var needsRefit = false

  package init(number: Int, context: DwindleContext) {
    self.number = number
    self.context = context
  }
}
