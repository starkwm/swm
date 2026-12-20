import CoreGraphics
import StarkSkyLight
import SwmCore

@testable import SwmLib

/// A platform with no windows, for command tests that only change settings.
@MainActor
final class EmptyPlatform: WindowPlatform, SpacePlatform {
  let mouseWarp = WindowMouseWarp(
    isOnScreen: { _ in false },
    displayFrames: { [] },
    warpCursor: { _ in .success },
    cursorWindowID: { nil }
  )

  private let activeSpace: UInt64?

  init(activeSpaceID: UInt64?) {
    activeSpace = activeSpaceID
  }

  var platform: Platform { Platform(windows: self, spaces: self) }

  func tilingSnapshot() -> TilingReconciliationSnapshot {
    TilingReconciliationSnapshot(windows: [], topology: nil)
  }

  func spaceMembership() -> [CGWindowID: Set<UInt64>] { [:] }

  func windowsWithUnavailableFacts(in windowIDs: Set<CGWindowID>) -> Set<CGWindowID> { [] }

  func ruleIdentity(for windowID: CGWindowID) -> WindowRuleIdentity? { nil }

  func description(of windowID: CGWindowID) -> String? { nil }

  func place(
    _ placement: WindowRulePlacement,
    windowID: CGWindowID,
    destination: TilingLayoutID,
    settings: SpaceSettings
  ) -> WindowRulePlacementResult { .deferred }

  func onScreenWindowIDs() -> [CGWindowID] { [] }

  func focusFrontmostWindow(at point: CGPoint) -> Bool { false }

  func moveToSpace(_ windowID: CGWindowID, index: Int) async throws {}

  func activeSpaceID() -> UInt64? { activeSpace }

  func allSpaceIDs() -> [UInt64] { [] }

  func displayIDs() -> [String] { [] }

  func spaceSnapshot() -> SpaceSnapshot? { nil }

  func topology(for windowIDs: [CGWindowID]) -> SpaceTopology? { nil }

  func spaceIDs(containing windowID: CGWindowID) -> [UInt64] { [] }

  func displayID(containingSpace spaceID: UInt64) -> String? { nil }

  func activate(index: Int) async throws -> SpaceSnapshot {
    throw IPCCommandError.internalError("EmptyPlatform cannot activate Spaces")
  }

  func move(
    _ windowID: CGWindowID,
    to target: WindowSpaceTarget,
    isValidWindow: () -> Bool
  ) async throws -> UInt64 {
    throw IPCCommandError.internalError("EmptyPlatform cannot move windows between Spaces")
  }
}
