import AppKit
import StarkSkyLight
import SwmCore

/// The platform backed by the Accessibility API, the window server and SkyLight.
@MainActor
final class LivePlatform: WindowPlatform, SpacePlatform {
  let mouseWarp = WindowMouseWarp()

  private let windows: Windows
  private let activation = SpaceActivation()
  private let transfer = WindowSpaceTransfer()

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
    WindowRulePlacementApplier(windows: windows, spaces: self)
      .apply(placement, to: windowID, destination: destination, settings: settings)
  }

  func moveToSpace(_ windowID: CGWindowID, index: Int) async throws {
    try await WindowRulePlacementApplier(windows: windows, spaces: self)
      .move(windowID, toSpace: index)
  }

  func onScreenWindowIDs() -> [CGWindowID] {
    WindowServerClient.shared.onScreenWindowIDs()
  }

  func focusFrontmostWindow(at point: CGPoint) -> Bool {
    WindowServerClient.shared.focusFrontmostWindow(at: point)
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

  func spaceSnapshot() -> SpaceSnapshot? {
    WindowServerClient.shared.spaceSnapshotIfAvailable()
  }

  func topology(for windowIDs: [CGWindowID]) -> SpaceTopology? {
    Spaces.snapshotTopology(for: windowIDs)
  }

  func spaceIDs(containing windowID: CGWindowID) -> [UInt64] {
    WindowServerClient.shared.spaceIDs(containing: windowID)
  }

  func displayID(containingSpace spaceID: UInt64) -> String? {
    WindowServerClient.shared.screenID(for: spaceID)
  }

  func activate(index: Int) async throws -> SpaceSnapshot {
    try await activation.activate(index: index)
  }

  func move(
    _ windowID: CGWindowID,
    to target: WindowSpaceTarget,
    isValidWindow: () -> Bool
  ) async throws -> UInt64 {
    try await transfer.move(windowID: windowID, to: target, isValidWindow: isValidWindow)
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
