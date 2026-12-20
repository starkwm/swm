import AppKit
import SwmCore

extension SpacePlatform {
  /// Moves a window to `target`, then calls `fit` with a frame that keeps it on screen when the
  /// destination Space is on another display.
  @discardableResult
  func move(
    _ window: Window,
    to target: WindowSpaceTarget,
    isValidWindow: () -> Bool,
    fit: (_ frame: CGRect, _ targetFrame: CGRect, _ destinationID: UInt64) throws -> Void
  ) async throws -> UInt64 {
    let destinationID = try await move(window.id, to: target, isValidWindow: isValidWindow)
    guard
      let targetScreen = NSScreen.screen(for: displayID(containingSpace: destinationID)),
      let frame = window.frame(),
      let sourceScreen = NSScreen.screen(containingLargestIntersectionWith: frame),
      sourceScreen.uuid != targetScreen.uuid
    else { return destinationID }

    let targetFrame = WindowDisplayTransfer(
      windowFrame: frame,
      sourceFrame: sourceScreen.axVisibleFrame,
      targetFrame: targetScreen.axVisibleFrame
    ).targetWindowFrame()
    try fit(frame, targetFrame, destinationID)
    return destinationID
  }
}
