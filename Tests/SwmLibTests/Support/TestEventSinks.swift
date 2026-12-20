@testable import SwmLib

/// An event sink for tests that never observe the system.
@MainActor
final class IgnoredEvents: EventSink {
  func post(_ event: RuntimeEvent) {}
}

/// An event sink that hands each event to a closure as soon as it is posted.
@MainActor
final class ClosureEvents: EventSink {
  private let handle: (RuntimeEvent) -> Void

  init(_ handle: @escaping (RuntimeEvent) -> Void) {
    self.handle = handle
  }

  func post(_ event: RuntimeEvent) { handle(event) }
}
