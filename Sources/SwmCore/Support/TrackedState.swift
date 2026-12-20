package struct TrackedState<Value: Equatable>: Equatable, CustomStringConvertible {
  package private(set) var current: Value?

  package private(set) var last: Value?

  private var lastKnown: Value?

  package var description: String {
    "current: \(current.map { "\($0)" } ?? "nil"), last: \(last.map { "\($0)" } ?? "nil")"
  }

  package init(current: Value?) {
    self.current = current
    last = current
  }

  package mutating func update(to value: Value) {
    guard value != current else { return }

    let previous = current ?? lastKnown
    lastKnown = nil
    current = value
    if previous != value {
      last = previous
    }
  }

  package mutating func invalidate() {
    guard let current else { return }

    lastKnown = current
    self.current = nil
  }
}

extension TrackedState: Sendable where Value: Sendable {}
