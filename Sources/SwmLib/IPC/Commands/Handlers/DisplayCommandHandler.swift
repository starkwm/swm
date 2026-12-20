import AppKit

@MainActor
struct DisplayCommandHandler {
  let screens: [DisplayCandidate]
  let sourceID: String?
  let recentID: String?
  let mouseLocation: CGPoint?
  let frontmostWindow: (String) -> Window?
  var warpCursor: (CGPoint) -> Void = { CGWarpMouseCursorPosition($0) }
  let focusAtPoint: (CGPoint) -> Bool

  func dispatch(id: String, target: DisplayTarget) -> IPCResponse {
    IPCCommandError.catching(id: id) {
      guard
        let targetID = target.displayID(
          from: sourceID,
          displays: screens,
          recentID: recentID,
          mouseLocation: mouseLocation
        ),
        let screen = screens.first(where: { $0.id == targetID })
      else {
        throw IPCCommandError.invalidRequest("could not locate display")
      }

      guard targetID != sourceID else { return .acknowledged(id: id) }

      if let window = frontmostWindow(targetID) {
        try window.focusOrThrow()
        return .acknowledged(id: id)
      }

      let center = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
      warpCursor(center)
      guard focusAtPoint(center) else {
        throw IPCCommandError.internalError("could not focus display")
      }

      return .acknowledged(id: id)
    }
  }
}

extension DisplayCommandHandler {
  init(windows: Windows, displays: Displays, platform: Platform) {
    self.init(
      screens: NSScreen.arrangedScreens.map { DisplayCandidate(id: $0.uuid, frame: $0.axFrame) },
      sourceID: Self.currentDisplayID(windows: windows, spaces: platform.spaces),
      recentID: displays.lastActiveDisplayID,
      mouseLocation: CGEvent(source: nil)?.location,
      frontmostWindow: {
        Self.frontmostWindow(on: $0, windows: windows, platform: platform.windows)
      },
      focusAtPoint: { platform.windows.focusFrontmostWindow(at: $0) }
    )
  }

  private static func currentDisplayID(windows: Windows, spaces: any SpacePlatform) -> String? {
    if let window = windows.currentFocusedWindowID.flatMap(windows.window(by:)),
      let frame = window.frame(),
      let screen = NSScreen.screen(containingLargestIntersectionWith: frame)
    {
      return screen.uuid
    }

    return spaces.activeSpaceID().flatMap(spaces.displayID(containingSpace:))
  }

  private static func frontmostWindow(
    on displayID: String,
    windows: Windows,
    platform: any WindowPlatform
  ) -> Window? {
    platform.onScreenWindowIDs()
      .lazy
      .compactMap(windows.window(by:))
      .first { window in
        guard !window.isMinimized, let frame = window.frame() else { return false }
        return NSScreen.screen(containingLargestIntersectionWith: frame)?.uuid == displayID
      }
  }
}
