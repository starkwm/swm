import AppKit
import SwmCore

@MainActor
struct WindowRulePlacementApplier {
  static func displayIDs() -> [String] { NSScreen.arrangedScreens.map(\.uuid) }

  let windows: Windows
  let spaces: Spaces

  var source: (Window) -> (frame: CGRect, bounds: CGRect)? = { window in
    guard let frame = window.frame(),
      let screen = NSScreen.screen(containingLargestIntersectionWith: frame)
    else { return nil }
    return (frame, screen.axVisibleFrame)
  }
  var targetBounds: (String) -> CGRect? = { id in
    NSScreen.arrangedScreens.first { $0.uuid == id }?.axVisibleFrame
  }
  var setFrame: (Window, CGRect, CGRect) -> WindowFrameMutationResult = {
    $0.setFrame($1, from: $2)
  }

  func apply(
    _ placement: WindowRulePlacement,
    to windowID: CGWindowID,
    destination: TilingLayoutID
  ) -> WindowRulePlacementResult {
    guard let window = windows.window(by: windowID), let (frame, bounds) = source(window),
      let target = targetBounds(destination.displayID)
    else { return .deferred }
    guard
      let targetFrame = placement.frame(
        from: frame,
        sourceBounds: bounds,
        targetBounds: target,
        settings: spaces.settings(for: destination.spaceID)
      )
    else { return .failed }
    let result = setFrame(window, targetFrame, frame)
    guard result == .success else {
      log("rule placement failed for window \(windowID): \(result)", level: .warn)
      return .failed
    }
    return .applied
  }

  func move(_ windowID: CGWindowID, toSpace index: Int) async throws {
    guard let window = windows.window(by: windowID) else {
      throw IPCCommandError.invalidRequest("window not found: \(windowID)")
    }
    try await WindowSpaceTransfer.shared.move(window, to: .index(index)) {
      windows.window(by: windowID) === window
    } fit: { frame, targetFrame, destinationID in
      let result = setFrame(window, targetFrame, frame)
      guard result == .success else {
        throw IPCCommandError.internalError(
          "window moved to Space \(destinationID), but display placement failed: \(result)"
        )
      }
    }
  }
}

extension WindowRulePlacement {
  func frame(
    from frame: CGRect,
    sourceBounds: CGRect,
    targetBounds: CGRect,
    settings: SpaceSettings
  ) -> CGRect? {
    if let grid { return grid.frame(in: targetBounds, settings: settings) }
    return WindowDisplayTransfer(
      windowFrame: frame,
      sourceFrame: sourceBounds,
      targetFrame: targetBounds
    ).targetWindowFrame()
  }
}
