import Testing

@testable import SwmLib

@Suite("WindowObservationContext")
@MainActor
struct WindowObservationContextTests {
  @Test("registered: finds a context by its callback token until it is invalidated")
  func registeredFindsAContextByItsCallbackTokenUntilItIsInvalidated() {
    let window = Window(id: 1)
    let first = WindowObservationContext(window: window, events: IgnoredEvents())
    let second = WindowObservationContext(window: window, events: IgnoredEvents())
    let firstToken = UInt(bitPattern: first.pointer)

    #expect(firstToken != UInt(bitPattern: second.pointer))
    #expect(WindowObservationContext.registered(token: firstToken) === first)

    first.invalidate()

    #expect(WindowObservationContext.registered(token: firstToken) == nil)
    #expect(WindowObservationContext.registered(token: UInt(bitPattern: second.pointer)) === second)
    second.invalidate()
  }
}
