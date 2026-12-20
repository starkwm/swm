import CoreGraphics
import SwmCore
import Testing

@testable import SwmLib

@Suite("WindowRulePlacement")
struct WindowRulePlacementTests {
  @Test("frame: applies grids in destination bounds and preserves display placement")
  func frameAppliesGridsInDestinationBoundsAndPreservesDisplayPlacement() throws {
    let source = CGRect(x: 0, y: 0, width: 1_000, height: 800)
    let target = CGRect(x: 1_000, y: -100, width: 1_600, height: 1_000)
    let original = CGRect(x: 100, y: 100, width: 500, height: 400)
    let grid = try #require(WindowGrid(argument: "2:1:1:0:1:1"))
    let placement = WindowRulePlacement(grid: grid, display: .index(2))
    #expect(
      placement.frame(
        from: original,
        sourceBounds: source,
        targetBounds: target,
        settings: .defaults
      )
        == CGRect(x: 1_800, y: -100, width: 800, height: 1_000)
    )
    var settings = SpaceSettings.defaults
    settings.padding = SpacePadding(top: 10, bottom: 10, left: 20, right: 20)
    settings.gap = 20
    #expect(
      placement.frame(
        from: original,
        sourceBounds: source,
        targetBounds: target,
        settings: settings
      )
        == CGRect(x: 1_810, y: -90, width: 770, height: 980)
    )
    #expect(
      WindowRulePlacement(display: .index(2)).frame(
        from: original,
        sourceBounds: source,
        targetBounds: target,
        settings: .defaults
      )
        == CGRect(x: 1_220, y: 50, width: 500, height: 400)
    )
  }

  @Test("apply: waits for the display and uses the destination Space padding")
  @MainActor
  func placementAfterDisplayReturns() throws {
    let windows = Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil)
    windows.windowsByID[1] = Window(id: 1)
    var settings = SpaceSettings.defaults
    settings.padding = SpacePadding(top: 20, bottom: 0, left: 0, right: 0)
    let source = CGRect(x: 0, y: 0, width: 1000, height: 800)
    var displays = [String: CGRect]()
    var applied = [CGRect]()
    let applier = WindowRulePlacementApplier(
      windows: windows,
      spaces: FakePlatform(),
      source: { _ in (source, source) },
      targetBounds: { displays[$0] },
      setFrame: { _, frame, _ in
        applied.append(frame)
        return .success
      }
    )
    let grid = try #require(WindowGrid(argument: "1:1:0:0:1:1"))
    let placement = WindowRulePlacement(grid: grid, display: .index(2))
    let destination = layoutID(11, displayID: "right")
    #expect(
      applier.apply(placement, to: 1, destination: destination, settings: settings) == .deferred)
    #expect(applied.isEmpty)

    displays["right"] = CGRect(x: 1000, y: -100, width: 800, height: 600)
    #expect(
      applier.apply(placement, to: 1, destination: destination, settings: settings) == .applied)
    #expect(applied == [CGRect(x: 1000, y: -80, width: 800, height: 580)])
  }

  @Test("frame: rejects exhausted destination bounds", arguments: [300, Int.max])
  func frameRejectsExhaustedDestinationBounds(value: Int) throws {
    let grid = try #require(WindowGrid(argument: "2:1:1:0:1:1"))
    let placement = WindowRulePlacement(grid: grid)
    let bounds = CGRect(x: -1440, y: -900, width: 300, height: 120)
    #expect(
      placement.frame(
        from: bounds,
        sourceBounds: bounds,
        targetBounds: bounds,
        settings: SpaceSettings(padding: .zero, gap: value)
      ) == nil
    )
  }
}
