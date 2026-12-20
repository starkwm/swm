import Testing

@testable import SwmCore

@Suite("TrackedState")
struct TrackedStateTests {
  @Test(
    "update: keeps the previous distinct value across repeated updates",
    arguments: [nil, 1] as [UInt64?]
  )
  func updateKeepsThePreviousDistinctValueAcrossRepeatedUpdates(initialID: UInt64?) {
    var state = TrackedState(current: initialID)

    state.update(to: 2)
    #expect(state.current == 2)
    #expect(state.last == initialID)

    state.update(to: 2)
    #expect(state.last == initialID)

    state.update(to: 3)
    state.update(to: 3)
    #expect(state.current == 3)
    #expect(state.last == 2)
  }

  @Test("invalidate: keeps history for the next known value")
  func invalidateKeepsHistoryForTheNextKnownValue() {
    var state = TrackedState<UInt64>(current: 1)
    state.update(to: 2)

    state.invalidate()
    #expect(state.current == nil)
    state.update(to: 2)
    #expect(state.current == 2)
    #expect(state.last == 1)

    state.invalidate()
    state.update(to: 3)
    #expect(state.current == 3)
    #expect(state.last == 2)
  }
}
