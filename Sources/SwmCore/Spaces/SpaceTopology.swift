import CoreGraphics

package struct SpaceTopology: Equatable {
  package let spacesByID: [UInt64: SpaceTopologyDescriptor]

  package let visibleSpaceIDByDisplayID: [String: UInt64]

  package let spaceIDsByWindowID: [CGWindowID: Set<UInt64>]

  package let displaysByID: [String: SpaceTopologyDisplay]

  package var activeSpaceID: UInt64? = nil

  package init(
    spacesByID: [UInt64: SpaceTopologyDescriptor], visibleSpaceIDByDisplayID: [String: UInt64],
    spaceIDsByWindowID: [CGWindowID: Set<UInt64>], displaysByID: [String: SpaceTopologyDisplay],
    activeSpaceID: UInt64? = nil
  ) {
    self.spacesByID = spacesByID
    self.visibleSpaceIDByDisplayID = visibleSpaceIDByDisplayID
    self.spaceIDsByWindowID = spaceIDsByWindowID
    self.displaysByID = displaysByID
    self.activeSpaceID = activeSpaceID
  }

  package var layoutIDs: Set<TilingLayoutID> {
    Set(
      spacesByID.values
        .filter { $0.type == .normal }
        .flatMap { layoutIDs(spaceID: $0.id, windowServerDisplayID: $0.displayID) }
    )
  }

  package var visibleLayoutIDs: Set<TilingLayoutID> {
    Set(
      visibleSpaceIDByDisplayID.flatMap { displayID, spaceID in
        guard spacesByID[spaceID]?.type == .normal else { return [TilingLayoutID]() }
        return layoutIDs(spaceID: spaceID, windowServerDisplayID: displayID)
      }
    )
  }

  private var windowServerDisplayIDs: Set<String> {
    Set(spacesByID.values.map(\.displayID))
      .union(visibleSpaceIDByDisplayID.keys)
  }

  package func normalSpaceIDs(for windowID: CGWindowID) -> Set<UInt64> {
    Set((spaceIDsByWindowID[windowID] ?? []).filter { spacesByID[$0]?.type == .normal })
  }

  package func layoutID(for windowID: CGWindowID, on displayID: String?) -> TilingLayoutID? {
    guard let displayID, displaysByID[displayID] != nil else { return nil }
    let normalSpaceIDs = normalSpaceIDs(for: windowID)
    guard normalSpaceIDs.count == 1, let spaceID = normalSpaceIDs.first else { return nil }
    let layoutID = TilingLayoutID(spaceID: spaceID, displayID: displayID)
    return layoutIDs.contains(layoutID) ? layoutID : nil
  }

  private func layoutIDs(
    spaceID: UInt64,
    windowServerDisplayID: String
  ) -> [TilingLayoutID] {
    if displaysByID[windowServerDisplayID] != nil {
      return [TilingLayoutID(spaceID: spaceID, displayID: windowServerDisplayID)]
    }

    guard windowServerDisplayIDs == [windowServerDisplayID] else { return [] }
    return displaysByID.keys.map { TilingLayoutID(spaceID: spaceID, displayID: $0) }
  }
}

package struct SpaceTopologyDescriptor: Equatable {
  package let id: UInt64

  package let displayID: String

  package let type: SpaceType

  package init(id: UInt64, displayID: String, type: SpaceType) {
    self.id = id
    self.displayID = displayID
    self.type = type
  }
}

package struct SpaceTopologyDisplay: Equatable {
  package let visibleFrame: CGRect

  package init(visibleFrame: CGRect) {
    self.visibleFrame = visibleFrame
  }
}
