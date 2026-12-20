import AppKit
import CoreGraphics
import StarkSkyLight
import SwmCore

@MainActor
public final class Spaces {
  static func all(
    in snapshot: SpaceSnapshot? = WindowServerClient.shared.spaceSnapshotIfAvailable()
  ) -> [Space] {
    var seen = Set<UInt64>()
    return (snapshot?.displays ?? []).flatMap(\.spaces).compactMap { space in
      guard seen.insert(space.id.rawValue).inserted else { return nil }
      return Space(id: space.id.rawValue, type: SwmCore.SpaceType(space.type))
    }
  }

  static func active() -> Space? {
    WindowServerClient.shared.activeSpace().map(Space.init(id:))
  }

  static func display(for space: Space) -> String? {
    WindowServerClient.shared.screenID(for: space.id)
  }

  static func topologyDisplays(
    _ displays: [(uuid: String, visibleFrame: CGRect)]
  ) -> [String: SpaceTopologyDisplay] {
    Dictionary(
      displays.map { ($0.uuid, SpaceTopologyDisplay(visibleFrame: $0.visibleFrame)) },
      uniquingKeysWith: { first, _ in first }
    )
  }

  /// The active Space when swm started, before any Space event arrived.
  let initialActiveSpaceID: UInt64?

  /// Reads the active Space from the window server.
  let activeSpaceProvider: () -> UInt64?

  public convenience init() throws {
    _ = try WindowServerClient.spaceClient.get()
    let provider = { WindowServerClient.shared.activeSpace() }
    self.init(activeSpaceID: provider(), activeSpaceProvider: provider)
  }

  init(activeSpaceID: UInt64?, activeSpaceProvider: @escaping () -> UInt64? = { nil }) {
    initialActiveSpaceID = activeSpaceID
    self.activeSpaceProvider = activeSpaceProvider
  }

  func snapshotTopology(
    for windowIDs: [CGWindowID],
    snapshot: () throws -> SpaceSnapshot = { try WindowServerClient.shared.spaceSnapshot() },
    membership: (CGWindowID) throws -> [UInt64] = {
      try WindowServerClient.spaceClient.get().spaceIDs(containing: $0).map(\.rawValue)
    },
    displays: () -> [String: SpaceTopologyDisplay] = {
      Spaces.topologyDisplays(NSScreen.screens.map { ($0.uuid, $0.axVisibleFrame) })
    }
  ) -> SpaceTopology? {
    do {
      let snapshot = try snapshot()
      guard snapshot.isComplete else { return nil }
      var spacesByID = [UInt64: SpaceTopologyDescriptor]()
      var visibleSpaceIDByDisplayID = [String: UInt64]()
      for display in snapshot.displays {
        visibleSpaceIDByDisplayID[display.id.rawValue] = display.currentSpaceID?.rawValue
        for space in display.spaces {
          spacesByID[space.id.rawValue] = SpaceTopologyDescriptor(
            id: space.id.rawValue,
            displayID: display.id.rawValue,
            type: SwmCore.SpaceType(space.type)
          )
        }
      }
      return SpaceTopology(
        spacesByID: spacesByID,
        visibleSpaceIDByDisplayID: visibleSpaceIDByDisplayID,
        spaceIDsByWindowID: Dictionary(
          windowIDs.map { windowID in
            do {
              return (windowID, Set(try membership(windowID)))
            } catch {
              log("could not read Space membership for window \(windowID): \(error)", level: .warn)
              return (windowID, [])
            }
          },
          uniquingKeysWith: { first, _ in first }
        ),
        displaysByID: displays(),
        activeSpaceID: snapshot.activeSpaceID?.rawValue
      )
    } catch {
      log("could not capture Space topology: \(error)", level: .warn)
      return nil
    }
  }
}
