import Testing

@testable import SwmLib

@Suite("DiscoveryRetryPolicy")
struct DiscoveryRetryPolicyTests {
  @Test("delay: doubles up to the maximum and ends after the last retry")
  func delayDoublesUpToTheMaximumAndEndsAfterTheLastRetry() throws {
    let policy = DiscoveryRetryPolicy.standard
    var previous = try #require(policy.delay(afterRetries: 0))
    #expect(previous == policy.initialDelay)
    #expect(previous <= policy.maximumDelay)

    for retry in 1..<policy.maximumRetries {
      let delay = try #require(policy.delay(afterRetries: retry))
      #expect(delay <= policy.maximumDelay)
      #expect(delay == min(previous * 2, policy.maximumDelay))
      previous = delay
    }

    #expect(policy.delay(afterRetries: policy.maximumRetries) == nil)
  }
}
