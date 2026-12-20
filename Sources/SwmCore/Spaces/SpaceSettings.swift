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

/// Gap and padding settings: defaults, plus overrides for single Spaces.
package struct SpaceSettingsStore: Equatable {
  package private(set) var defaults = SpaceSettings.defaults

  private var bySpaceID = [UInt64: SpaceSettings]()

  package init() {}

  package func settings(for spaceID: UInt64) -> SpaceSettings {
    bySpaceID[spaceID] ?? defaults
  }

  /// Applies `transform` to the defaults and to every Space override.
  package mutating func updateAll(_ transform: (inout SpaceSettings) -> Void) {
    transform(&defaults)
    for id in bySpaceID.keys {
      transform(&bySpaceID[id, default: defaults])
    }
  }

  package func snapshot() -> SpaceSettingsSnapshot {
    SpaceSettingsSnapshot(defaults: defaults, bySpaceID: bySpaceID)
  }

  package mutating func restore(_ snapshot: SpaceSettingsSnapshot) {
    defaults = snapshot.defaults
    bySpaceID = snapshot.bySpaceID
  }

  /// Drops the overrides of Spaces that no longer exist.
  package mutating func retain(for spaceIDs: Set<UInt64>) {
    bySpaceID = bySpaceID.filter { spaceIDs.contains($0.key) }
  }

  package mutating func setPadding(_ padding: SpacePadding, for spaceID: UInt64) {
    bySpaceID[spaceID, default: defaults].padding = padding
  }

  package mutating func setGap(_ gap: Int, for spaceID: UInt64) {
    bySpaceID[spaceID, default: defaults].gap = max(0, gap)
  }
}
