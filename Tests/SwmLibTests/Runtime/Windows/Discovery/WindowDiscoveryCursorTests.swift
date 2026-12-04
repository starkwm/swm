import Testing

@testable import SwmLib

@Suite("WindowDiscoveryCursor")
struct WindowDiscoveryCursorTests {
  @Test("nextBatch: covers every token once, then wraps")
  func nextBatchCoversEveryTokenOnceThenWraps() {
    var cursor = WindowDiscoveryCursor()
    var covered = 0
    var passes = 0
    var previous: ClosedRange<Int>?

    while covered <= WindowDiscoveryCursor.maximumTokenID {
      passes += 1
      if passes > WindowDiscoveryCursor.maximumTokenID + 1 {
        Issue.record("nextBatch did not cover the token space")
        return
      }

      let batch = cursor.nextBatch()
      if let previous {
        #expect(batch.lowerBound == previous.upperBound + 1)
      } else {
        #expect(batch.lowerBound == 0)
      }
      covered += batch.count
      previous = batch
    }

    #expect(covered == WindowDiscoveryCursor.maximumTokenID + 1)
    #expect(previous?.upperBound == WindowDiscoveryCursor.maximumTokenID)
    #expect(cursor.nextBatch().lowerBound == 0)
  }
}
