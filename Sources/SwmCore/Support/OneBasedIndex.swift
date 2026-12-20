extension Int {
  /// Parses a positive, one-based index such as a display or Space number.
  package init?(oneBasedIndex argument: String) {
    guard let index = Int(argument), index > 0 else { return nil }
    self = index
  }
}

extension Array {
  package func element(atOneBasedIndex index: Int) -> Element? {
    indices.contains(index - 1) ? self[index - 1] : nil
  }
}
