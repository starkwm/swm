import AppKit
import SwmCore

/// The platform backed by the Accessibility API, the window server and SkyLight.
@MainActor
final class LivePlatform: WindowPlatform, SpacePlatform {
  private let windows: Windows

  init(windows: Windows) {
    self.windows = windows
  }

  // MARK: Windows

  func tilingSnapshot() -> TilingReconciliationSnapshot {
    let snapshots = windows.allWindows().map { $0.tilingSnapshot() }
    return TilingReconciliationSnapshot(
      windows: snapshots,
      topology: topology(for: snapshots.map(\.id))
    )
  }

  func spaceMembership() -> [CGWindowID: Set<UInt64>] {
    Dictionary(
      uniqueKeysWithValues: windows.allWindows().map { window in
        (window.id, Set(WindowServerClient.shared.spaceIDs(containing: window.id)))
      }
    )
  }

  func windowsWithUnavailableFacts(in windowIDs: Set<CGWindowID>) -> Set<CGWindowID> {
    windowIDs.filter { windows.window(by: $0)?.hasUnavailableTilingFacts ?? false }
  }

  func ruleIdentity(for windowID: CGWindowID) -> WindowRuleIdentity? {
    windows.window(by: windowID)?.ruleIdentity
  }

  func description(of windowID: CGWindowID) -> String? {
    windows.window(by: windowID)?.description
  }

  func place(
    _ placement: WindowRulePlacement,
    windowID: CGWindowID,
    destination: TilingLayoutID,
    settings: SpaceSettings
  ) -> WindowRulePlacementResult {
    WindowRulePlacementApplier(windows: windows)
      .apply(placement, to: windowID, destination: destination, settings: settings)
  }

  func moveToSpace(_ windowID: CGWindowID, index: Int) async throws {
    try await WindowRulePlacementApplier(windows: windows).move(windowID, toSpace: index)
  }

  /// The tracked window under `point`, for telling which window a drag started on.
  func trackedWindowID(at point: CGPoint) -> CGWindowID? {
    guard let id = WindowServerClient.shared.frontmostWindowID(at: point),
      windows.window(by: id) != nil
    else { return nil }
    return id
  }

  // MARK: Spaces

  func activeSpaceID() -> UInt64? {
    WindowServerClient.shared.activeSpace()
  }

  func allSpaceIDs() -> [UInt64] {
    WindowServerClient.shared.allSpaceIDs()
  }

  func displayIDs() -> [String] {
    NSScreen.arrangedScreens.map(\.uuid)
  }

  func topology(for windowIDs: [CGWindowID]) -> SpaceTopology? {
    Spaces.snapshotTopology(for: windowIDs)
  }
}

extension Platform {
  /// The platform the daemon runs on, tracking `windows`.
  public static func live(windows: Windows) -> Platform {
    let live = LivePlatform(windows: windows)
    let frames = WindowFrameReconciler(
      currentFrame: { windows.window(by: $0)?.frame() },
      delivery: AnimationFrameDelivery(windows: windows)
    )
    frames.monitorInteractions { live.trackedWindowID(at: $0) }
    return Platform(windows: live, spaces: live, frames: frames)
  }
}
