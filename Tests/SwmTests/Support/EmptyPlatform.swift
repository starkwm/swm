import CoreGraphics
import SwmCore

@testable import SwmLib

/// A platform with no windows, for command tests that only change settings.
@MainActor
final class EmptyPlatform: WindowPlatform, SpacePlatform {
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

  func moveToSpace(_ windowID: CGWindowID, index: Int) async throws {}

  func activeSpaceID() -> UInt64? { activeSpace }

  func allSpaceIDs() -> [UInt64] { [] }

  func displayIDs() -> [String] { [] }

  func topology(for windowIDs: [CGWindowID]) -> SpaceTopology? { nil }
}
