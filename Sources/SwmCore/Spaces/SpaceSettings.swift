package struct SpaceSettings: Equatable {
  package static let defaults = SpaceSettings(
    padding: .zero,
    gap: 0
  )

  package var padding: SpacePadding

  package var gap: Int

  package init(padding: SpacePadding, gap: Int) {
    self.padding = padding
    self.gap = gap
  }
}

package struct SpacePadding: Equatable {
  package static let zero = SpacePadding(top: 0, bottom: 0, left: 0, right: 0)

  package var top: Int

  package var bottom: Int

  package var left: Int

  package var right: Int

  package init(top: Int, bottom: Int, left: Int, right: Int) {
    self.top = top
    self.bottom = bottom
    self.left = left
    self.right = right
  }

  package func clamped() -> SpacePadding {
    SpacePadding(
      top: max(0, top),
      bottom: max(0, bottom),
      left: max(0, left),
      right: max(0, right)
    )
  }
}

package struct SpaceSettingsSnapshot: Equatable {
  package let defaults: SpaceSettings
  package let bySpaceID: [UInt64: SpaceSettings]

  package init(defaults: SpaceSettings, bySpaceID: [UInt64: SpaceSettings]) {
    self.defaults = defaults
    self.bySpaceID = bySpaceID
  }
}
