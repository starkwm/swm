package struct TilingLayoutID: Hashable, Comparable {
  package let spaceID: UInt64

  package let displayID: String

  package init(spaceID: UInt64, displayID: String) {
    self.spaceID = spaceID
    self.displayID = displayID
  }

  package static func < (lhs: Self, rhs: Self) -> Bool {
    (lhs.spaceID, lhs.displayID) < (rhs.spaceID, rhs.displayID)
  }
}
