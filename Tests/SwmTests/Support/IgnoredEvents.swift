@testable import SwmLib

/// An event sink for tests that never observe the system.
@MainActor
final class IgnoredEvents: EventSink {
  func post(_ event: RuntimeEvent) {}
}
