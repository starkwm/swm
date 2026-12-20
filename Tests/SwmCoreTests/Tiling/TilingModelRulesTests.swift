import CoreGraphics
import Testing

@testable import SwmCore

@Suite("TilingModel rules")
struct TilingModelRulesTests {
  private static let grid = WindowGrid(argument: "2:1:1:0:1:1")

  private static func place(
    _ placement: WindowRulePlacement,
    in model: inout TilingModel,
    window snapshot: TilingWindowSnapshot = window(id: 1),
    context: RulePlacementContext = RulePlacementContext(
      spaceIDs: [10, 11], displayIDs: ["display"])
  ) -> [TilingEffect] {
    var actions = WindowRuleActions()
    actions.placement = placement
    let topology = model.topology!
    return model.effects {
      $0.applyRulePlacements(
        [snapshot.id: actions],
        windows: [snapshot],
        topology: topology,
        context: context,
        effects: &$1
      )
    }
  }

  private static func placeWindow(_ placement: WindowRulePlacement) -> [TilingEffect] {
    [
      .prepareForSynchronousMutation(1),
      .placeWindow(placement, 1, destination: layoutID(10), settings: .defaults),
    ]
  }

  @Test(
    "applyRulePlacements: grids only resizable windows that float",
    arguments: [
      (LayoutSelection.float, false, true, true),
      (.master, false, true, false),
      (.master, true, true, true),
      (.float, false, false, false),
    ]
  )
  func applyRulePlacementsGridsOnlyResizableWindowsThatFloat(
    selection: LayoutSelection,
    floating: Bool,
    resizable: Bool,
    placed: Bool
  ) {
    var model = TilingModel.tiling([1], selection: selection)
    model.windows[1]?.floatingOverride = floating
    let snapshot = TilingWindowSnapshot(
      id: 1,
      displayID: "display",
      subrole: "AXStandardWindow",
      isMinimized: false,
      isMovable: true,
      isResizable: resizable
    )

    let effects = Self.place(WindowRulePlacement(grid: Self.grid), in: &model, window: snapshot)

    #expect(effects == (placed ? Self.placeWindow(WindowRulePlacement(grid: Self.grid)) : []))
  }

  @Test(
    "finishRulePlacement: retries only deferred placements",
    arguments: [WindowRulePlacementResult.applied, .failed, .deferred]
  )
  func finishRulePlacementRetriesOnlyDeferredPlacements(result: WindowRulePlacementResult) {
    var model = TilingModel.tiling([1])
    let placement = WindowRulePlacement(grid: Self.grid)

    let first = Self.place(placement, in: &model)
    model.finishRulePlacement(placement, for: 1, result: result)
    let moved = model.takeRuleMovedWindowIDs()
    let second = Self.place(placement, in: &model)

    #expect(first == Self.placeWindow(placement))
    #expect(second == (result == .deferred ? first : []))
    #expect(moved == (result == .deferred ? [] : [1]))
    #expect(model.takeRuleMovedWindowIDs().isEmpty)
  }

  @Test(
    "applyRulePlacements: waits for windows the platform cannot place yet",
    arguments: ["interacting", "moving", "minimized", "dialog", "hidden"]
  )
  func applyRulePlacementsWaitsForWindowsThePlatformCannotPlaceYet(reason: String) {
    var model = TilingModel.tiling(
      [1], spaceIDs: [10, 11], visibleSpaceID: reason == "hidden" ? 11 : 10)
    var context = RulePlacementContext(spaceIDs: [10, 11], displayIDs: ["display"])
    var snapshot = window(id: 1)
    switch reason {
    case "interacting": context.interactingWindowIDs = [1]
    case "moving": model.movingWindowIDs = [1]
    case "minimized":
      snapshot = TilingWindowSnapshot(
        id: 1, displayID: "display", subrole: "AXStandardWindow", isMinimized: true,
        isMovable: true, isResizable: true)
    case "dialog":
      snapshot = TilingWindowSnapshot(
        id: 1, displayID: "display", subrole: "AXDialog", isMinimized: false, isMovable: true,
        isResizable: true)
    default: break
    }
    let placement = WindowRulePlacement(grid: Self.grid)

    let waiting = Self.place(placement, in: &model, window: snapshot, context: context)
    model.topology = TilingModel.tiling([1], spaceIDs: [10, 11]).topology
    model.movingWindowIDs = []
    let ready = Self.place(placement, in: &model)

    #expect(waiting.isEmpty)
    #expect(ready == Self.placeWindow(placement))
  }

  @Test(
    "applyRulePlacements: moves a window to another Space once",
    arguments: [
      (1, [TilingEffect](), 1),
      (2, [.prepareForSynchronousMutation(1), .moveToSpace(1, index: 2)], 2),
      (3, [], nil),
    ]
  )
  func applyRulePlacementsMovesAWindowToAnotherSpaceOnce(
    space: Int,
    expected: [TilingEffect],
    applied: Int?
  ) {
    var model = TilingModel.tiling([1], spaceIDs: [10, 11])

    let first = Self.place(WindowRulePlacement(space: space), in: &model)
    let second = Self.place(WindowRulePlacement(space: space), in: &model)

    #expect(first == expected)
    #expect(second.isEmpty)
    #expect(model.windows[1]?.appliedPlacement?.space == applied)
  }

  @Test("applyRulePlacements: transfers tiled windows and defers their grid until they float")
  func applyRulePlacementsTransfersTiledWindowsAndDefersTheirGridUntilTheyFloat() {
    var model = TilingModel.tiling([1], selection: .master)
    let desired = WindowRulePlacement(grid: Self.grid, display: .index(1))
    let transfer = WindowRulePlacement(display: .index(1))

    let transferred = Self.place(desired, in: &model)
    model.finishRulePlacement(transfer, for: 1, result: .applied)
    let tiled = Self.place(desired, in: &model)
    model.windows[1]?.floatingOverride = true
    let floated = Self.place(desired, in: &model)

    #expect(transferred == Self.placeWindow(transfer))
    #expect(tiled.isEmpty)
    #expect(floated == Self.placeWindow(WindowRulePlacement(grid: Self.grid)))
    #expect(Self.place(WindowRulePlacement(display: .index(2)), in: &model).isEmpty)
  }

  @Test("applyRulePlacements: applies again after the rules stop and start matching")
  func applyRulePlacementsAppliesAgainAfterTheRulesStopAndStartMatching() {
    var model = TilingModel.tiling([1])
    let placement = WindowRulePlacement(grid: Self.grid)
    _ = Self.place(placement, in: &model)
    model.finishRulePlacement(placement, for: 1, result: .applied)

    let topology = model.topology!
    _ = model.effects {
      $0.applyRulePlacements(
        [:],
        windows: [window(id: 1)],
        topology: topology,
        context: RulePlacementContext(),
        effects: &$1
      )
    }

    #expect(model.windows[1]?.appliedPlacement == nil)
    #expect(Self.place(placement, in: &model) == Self.placeWindow(placement))
  }

  @Test("titleChangeAltersRules: only when a title rule changes the window's actions")
  func titleChangeAltersRulesOnlyWhenATitleRuleChangesTheWindowsActions() throws {
    var model = TilingModel.tiling([1])
    let projects = WindowRuleIdentity(app: nil, title: "Projects", bundleID: nil)
    let other = WindowRuleIdentity(app: nil, title: "Other", bundleID: nil)
    model.rules = [try WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"])]
    model.windows[1]?.ruleActions = WindowRuleActions.resolve(model.rules, for: projects)

    #expect(!model.titleChangeAltersRules(for: other, windowID: 1))

    model.rules.append(try WindowRule.parse(arguments: ["title=^Projects$", "manage=off"]))
    model.windows[1]?.ruleActions = WindowRuleActions.resolve(model.rules, for: projects)

    #expect(!model.titleChangeAltersRules(for: projects, windowID: 1))
    #expect(model.titleChangeAltersRules(for: other, windowID: 1))
  }
}
