import CoreGraphics
import StarkSkyLight
import SwmCore

/// Window reads and writes that the tiling shell needs from macOS.
@MainActor
protocol WindowPlatform: AnyObject {
  /// The tiling facts of every tracked window, with the Space topology they sit in.
  func tilingSnapshot() -> TilingReconciliationSnapshot

  /// The Spaces each tracked window belongs to.
  func spaceMembership() -> [CGWindowID: Set<UInt64>]

  /// The windows among `windowIDs` whose Accessibility facts still cannot be read.
  func windowsWithUnavailableFacts(in windowIDs: Set<CGWindowID>) -> Set<CGWindowID>

  func ruleIdentity(for windowID: CGWindowID) -> WindowRuleIdentity?

  /// A description of the window for logs, or `nil` when it is not tracked.
  func description(of windowID: CGWindowID) -> String?

  /// Moves a window to the frame a rule placement asks for.
  func place(
    _ placement: WindowRulePlacement,
    windowID: CGWindowID,
    destination: TilingLayoutID,
    settings: SpaceSettings
  ) -> WindowRulePlacementResult

  /// Moves a window to the Space at `index`, keeping it on screen if the display changes.
  func moveToSpace(_ windowID: CGWindowID, index: Int) async throws

  /// Moves the mouse cursor to windows.
  var mouseWarp: WindowMouseWarp { get }

  /// On-screen window IDs, front to back.
  func onScreenWindowIDs() -> [CGWindowID]

  /// Focuses the frontmost window under `point`, returning whether it succeeded.
  func focusFrontmostWindow(at point: CGPoint) -> Bool
}

/// Space reads that the tiling shell and IPC need from macOS.
@MainActor
protocol SpacePlatform: AnyObject {
  func activeSpaceID() -> UInt64?

  /// Every Space ID, in Mission Control order.
  func allSpaceIDs() -> [UInt64]

  /// Every display ID, in arrangement order.
  func displayIDs() -> [String]

  /// The window server's Spaces and displays, or `nil` when they cannot be read.
  func spaceSnapshot() -> SpaceSnapshot?

  /// The Spaces and displays, with the Space membership of `windowIDs`.
  func topology(for windowIDs: [CGWindowID]) -> SpaceTopology?

  func spaceIDs(containing windowID: CGWindowID) -> [UInt64]

  /// The display showing the Space, or `nil` when the Space is unknown.
  func displayID(containingSpace spaceID: UInt64) -> String?

  /// Switches to the Space at the 1-based `index` and waits until the window server confirms it.
  func activate(index: Int) async throws -> SpaceSnapshot

  /// Moves a window to `target` and waits until the window server confirms it, returning the
  /// destination Space ID.
  @discardableResult
  func move(
    _ windowID: CGWindowID,
    to target: WindowSpaceTarget,
    isValidWindow: () -> Bool
  ) async throws -> UInt64
}

/// The macOS services swm uses, created once at startup and injected into the shell.
@MainActor
public struct Platform {
  let windows: any WindowPlatform
  let spaces: any SpacePlatform
  let frames: WindowFrameReconciler?

  init(
    windows: any WindowPlatform,
    spaces: any SpacePlatform,
    frames: WindowFrameReconciler? = nil
  ) {
    self.windows = windows
    self.spaces = spaces
    self.frames = frames
  }
}
