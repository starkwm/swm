import CoreGraphics
import Testing

@testable import SwmLib

@Suite("RemoteWindowScan")
struct RemoteWindowScanTests {
  @Test("finishBatch: skips only windows that a whole cycle left unresolved")
  func finishBatchSkipsOnlyWindowsThatAWholeCycleLeftUnresolved() {
    var scan = RemoteWindowScan()
    #expect(completeCycle(&scan) { pass in pass == 0 ? [1] : [1, 2] })
    #expect(scan.scannableWindowIDs([1, 2]) == [2])

    #expect(completeCycle(&scan) { _ in [1, 2] })
    #expect(scan.scannableWindowIDs([1, 2]).isEmpty)
  }

  @Test("finishBatch: does not exhaust a window resolved during the cycle")
  func finishBatchDoesNotExhaustAWindowResolvedDuringTheCycle() {
    var scan = RemoteWindowScan()
    #expect(
      completeCycle(
        &scan,
        scannedAtPass: { pass in pass == 0 ? [1, 2] : [1] },
        unresolvedAtPass: { _ in [1] }
      )
    )

    #expect(scan.exhaustedWindowIDs == [1])
    #expect(scan.scannableWindowIDs([1, 2]) == [2])
  }

  @Test("retainWindows: rescans a reused window ID")
  func retainWindowsRescansAReusedWindowID() {
    var scan = RemoteWindowScan()
    #expect(completeCycle(&scan) { _ in [1] })
    #expect(scan.scannableWindowIDs([1]).isEmpty)

    scan.retainWindows([])

    #expect(scan.scannableWindowIDs([1]) == [1])
  }

  private func completeCycle(
    _ scan: inout RemoteWindowScan,
    scannedAtPass: ((Int) -> [CGWindowID])? = nil,
    unresolvedAtPass: @escaping (Int) -> [CGWindowID]
  ) -> Bool {
    let exhaustedBefore = scan.exhaustedWindowIDs
    var passes = 0
    while scan.exhaustedWindowIDs == exhaustedBefore && passes < 64 {
      let unresolved = unresolvedAtPass(passes)
      let scanned = scannedAtPass?(passes) ?? unresolved
      _ = scan.nextBatch(for: scan.scannableWindowIDs(scanned))
      scan.finishBatch(unresolved: unresolved)
      passes += 1
    }
    return scan.exhaustedWindowIDs != exhaustedBefore
  }
}
