import CoreGraphics

package struct TilingLayoutState: Equatable, Sendable {
  package var selection: LayoutSelection

  package var masterRatio: CGFloat

  package var masterPlacement: MasterPlacement

  package var splitRatio: CGFloat

  package var preserveSplitDirections: Bool

  package var tree: TilingTree?

  package var omittedWindowIDs: Set<CGWindowID>

  package var focusedWindowID: CGWindowID?

  package init(
    selection: LayoutSelection, masterRatio: CGFloat, masterPlacement: MasterPlacement,
    splitRatio: CGFloat, preserveSplitDirections: Bool, tree: TilingTree? = nil,
    omittedWindowIDs: Set<CGWindowID>, focusedWindowID: CGWindowID? = nil
  ) {
    self.selection = selection
    self.masterRatio = masterRatio
    self.masterPlacement = masterPlacement
    self.splitRatio = splitRatio
    self.preserveSplitDirections = preserveSplitDirections
    self.tree = tree
    self.omittedWindowIDs = omittedWindowIDs
    self.focusedWindowID = focusedWindowID
  }

  package var settings: TilingLayoutSettings {
    TilingLayoutSettings(
      selection: selection,
      masterRatio: masterRatio,
      masterPlacement: masterPlacement,
      splitRatio: splitRatio,
      preserveSplitDirections: preserveSplitDirections
    )
  }

  package mutating func setSplitRatio(_ ratio: CGFloat) {
    splitRatio = ratio
    tree = tree?.settingSplitRatios(ratio)
  }

  package mutating func setPreserveSplitDirections(_ enabled: Bool) {
    preserveSplitDirections = enabled
    if !enabled {
      tree = tree?.clearingSplitDirections()
    }
  }

  package mutating func restore(_ settings: TilingLayoutSettings) {
    selection = settings.selection
    masterRatio = settings.masterRatio
    masterPlacement = settings.masterPlacement
    if splitRatio != settings.splitRatio {
      setSplitRatio(settings.splitRatio)
    }
    if preserveSplitDirections != settings.preserveSplitDirections {
      setPreserveSplitDirections(settings.preserveSplitDirections)
    }
  }
}

package struct TilingLayoutSettings: Equatable {
  package let selection: LayoutSelection
  package let masterRatio: CGFloat
  package let masterPlacement: MasterPlacement
  package let splitRatio: CGFloat
  package let preserveSplitDirections: Bool
}
