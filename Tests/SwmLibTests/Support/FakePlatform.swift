import CoreGraphics
import StarkSkyLight
import SwmCore

@testable import SwmLib

/// An in-memory platform that returns what the test supplies.
@MainActor
final class FakePlatform: WindowPlatform, SpacePlatform {
  typealias RulePlacementHandler = (
    WindowRulePlacement, CGWindowID, TilingLayoutID, SpaceSettings
  ) -> WindowRulePlacementResult

  var snapshot: () -> TilingReconciliationSnapshot
  var activeSpace: UInt64?
  var windowSpaceMembership: (() -> [CGWindowID: Set<UInt64>])?
  var unavailableFacts: ((Set<CGWindowID>) -> Set<CGWindowID>)?
  var rulePlacement: RulePlacementHandler
  var ruleDisplayIDs: () -> [String]
  var ruleSpaceIDs: () -> [UInt64]
  var ruleSpaceMove: (CGWindowID, Int) async throws -> Void
  var windowSpaceMove: ((CGWindowID, WindowSpaceTarget) throws -> UInt64)?
  var mouseWarp = WindowMouseWarp(
    isOnScreen: { _ in false },
    displayFrames: { [] },
    warpCursor: { _ in .success },
    cursorWindowID: { nil }
  )

  init(
    snapshot: @escaping () -> TilingReconciliationSnapshot = {
      TilingReconciliationSnapshot(windows: [], topology: nil)
    },
    activeSpaceID: UInt64? = nil,
    windowSpaceMembership: (() -> [CGWindowID: Set<UInt64>])? = nil,
    unavailableFacts: ((Set<CGWindowID>) -> Set<CGWindowID>)? = nil,
    rulePlacement: RulePlacementHandler? = nil,
    ruleDisplayIDs: @escaping () -> [String] = { [] },
    ruleSpaceIDs: @escaping () -> [UInt64] = { [] },
    ruleSpaceMove: @escaping (CGWindowID, Int) async throws -> Void = { _, _ in }
  ) {
    self.snapshot = snapshot
    activeSpace = activeSpaceID
    self.windowSpaceMembership = windowSpaceMembership
    self.unavailableFacts = unavailableFacts
    self.rulePlacement = rulePlacement ?? { _, _, _, _ in .deferred }
    self.ruleDisplayIDs = ruleDisplayIDs
    self.ruleSpaceIDs = ruleSpaceIDs
    self.ruleSpaceMove = ruleSpaceMove
  }

  func platform(frames: WindowFrameReconciler? = nil) -> Platform {
    Platform(windows: self, spaces: self, frames: frames)
  }

  func tilingSnapshot() -> TilingReconciliationSnapshot { snapshot() }

  func spaceMembership() -> [CGWindowID: Set<UInt64>] {
    windowSpaceMembership?() ?? snapshot().topology?.spaceIDsByWindowID ?? [:]
  }

  func windowsWithUnavailableFacts(in windowIDs: Set<CGWindowID>) -> Set<CGWindowID> {
    if let unavailableFacts { return unavailableFacts(windowIDs) }
    return Set(
      snapshot().windows.filter { windowIDs.contains($0.id) && $0.hasUnavailableFacts }.map(\.id)
    )
  }

  func ruleIdentity(for windowID: CGWindowID) -> WindowRuleIdentity? {
    snapshot().windows.first { $0.id == windowID }.map {
      WindowRuleIdentity(app: $0.app, title: $0.title, bundleID: $0.bundleID)
    }
  }

  func description(of windowID: CGWindowID) -> String? { nil }

  func place(
    _ placement: WindowRulePlacement,
    windowID: CGWindowID,
    destination: TilingLayoutID,
    settings: SpaceSettings
  ) -> WindowRulePlacementResult {
    rulePlacement(placement, windowID, destination, settings)
  }

  func onScreenWindowIDs() -> [CGWindowID] { [] }

  func focusFrontmostWindow(at point: CGPoint) -> Bool { false }

  func moveToSpace(_ windowID: CGWindowID, index: Int) async throws {
    try await ruleSpaceMove(windowID, index)
  }

  func activeSpaceID() -> UInt64? { activeSpace }

  func allSpaceIDs() -> [UInt64] { ruleSpaceIDs() }

  func displayIDs() -> [String] { ruleDisplayIDs() }

  func spaceSnapshot() -> SpaceSnapshot? { nil }

  func topology(for windowIDs: [CGWindowID]) -> SpaceTopology? { snapshot().topology }

  func spaceIDs(containing windowID: CGWindowID) -> [UInt64] {
    Array(spaceMembership()[windowID] ?? [])
  }

  func displayID(containingSpace spaceID: UInt64) -> String? {
    snapshot().topology?.spacesByID[spaceID]?.displayID
  }

  func activate(index: Int) async throws -> SpaceSnapshot {
    throw IPCCommandError.internalError("FakePlatform cannot activate Spaces")
  }

  func move(
    _ windowID: CGWindowID,
    to target: WindowSpaceTarget,
    isValidWindow: () -> Bool
  ) async throws -> UInt64 {
    guard let windowSpaceMove else {
      throw IPCCommandError.internalError("FakePlatform cannot move windows between Spaces")
    }
    return try windowSpaceMove(windowID, target)
  }
}
