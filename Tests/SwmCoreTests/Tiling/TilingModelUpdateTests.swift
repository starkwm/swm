import CoreGraphics
import Testing

@testable import SwmCore

@Suite("TilingModel update")
struct TilingModelUpdateTests {
  private static let grid = WindowGrid(argument: "2:1:1:0:1:1")

  @Test(
    "reconcile: reads the windows again only when a rule placement moved one",
    arguments: [WindowRulePlacementResult.applied, .failed, .deferred]
  )
  func reconcileReadsTheWindowsAgainOnlyWhenARulePlacementMovedOne(
    result: WindowRulePlacementResult
  ) throws {
    var model = TilingModel.tiling([1])
    model.rules = [try WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"])]
    let snapshot = TilingSnapshot(windows: [window(id: 1)], topology: model.topology)
    let placement = WindowRulePlacement(grid: Self.grid)

    let requested = model.update(.command(.reconcile(reflow: false))).effects
    let placing = model.update(.snapshot(snapshot)).effects
    let finished = model.update(.placementFinished(placement, 1, result)).effects

    #expect(requested == [.readSnapshot(ruleTargets: false)])
    #expect(
      placing == [
        .prepareForSynchronousMutation(1),
        .placeWindow(placement, 1, destination: layoutID(10), settings: .defaults),
      ]
    )
    if result == .deferred {
      #expect(finished.last == .reconciled(liveWindowIDs: [1]))
      #expect(model.pendingReconcile == nil)
    } else {
      #expect(finished == [.readSnapshot(ruleTargets: false)])
      let refreshed = model.update(.snapshot(snapshot)).effects
      #expect(refreshed.last == .reconciled(liveWindowIDs: [1]))
      #expect(model.pendingReconcile == nil)
      #expect(!model.windows[1]!.ruleMoved)
    }
  }

  @Test("reconcile: a request while one is pending joins it")
  func reconcileARequestWhileOneIsPendingJoinsIt() {
    var model = TilingModel.tiling([1, 2], selection: .master)
    let snapshot = TilingSnapshot(
      windows: [window(id: 1), window(id: 2)], topology: model.topology)

    let first = model.update(.command(.reconcile(reflow: false))).effects
    let second = model.update(.command(.reconcile(reflow: true))).effects
    let finished = model.update(.snapshot(snapshot)).effects

    #expect(first == [.readSnapshot(ruleTargets: false)])
    #expect(second.isEmpty)
    #expect(
      finished.last
        == .applyFrames([
          1: CGRect(x: 0, y: 0, width: 500, height: 800),
          2: CGRect(x: 500, y: 0, width: 500, height: 800),
        ])
    )
    #expect(model.pendingReconcile == nil)
  }

  @Test("reconcile: suspends without a topology and still finishes")
  func reconcileSuspendsWithoutATopologyAndStillFinishes() {
    var model = TilingModel.tiling([1, 2], selection: .master)
    let layouts = model.layouts

    _ = model.update(.command(.reconcile(reflow: true)))
    let effects = model.update(.snapshot(TilingSnapshot(windows: [], topology: nil))).effects

    #expect(effects == [.cancelAllAnimations])
    #expect(model.topology == nil)
    #expect(model.layouts == layouts)
    #expect(model.pendingReconcile == nil)
  }

  @Test("snapshot: asks for the Space and display lists only when rules target them")
  func snapshotAsksForTheSpaceAndDisplayListsOnlyWhenRulesTargetThem() throws {
    var model = TilingModel.tiling([1])
    model.rules = [try WindowRule.parse(arguments: ["manage=off"])]
    let plain = model.update(.command(.reconcile(reflow: false))).effects
    model.pendingReconcile = nil
    model.rules.append(try WindowRule.parse(arguments: ["space=2"]))
    let targeted = model.update(.command(.reconcile(reflow: false))).effects

    #expect(plain == [.readSnapshot(ruleTargets: false)])
    #expect(targeted == [.readSnapshot(ruleTargets: true)])
  }

  @Test("spaceMoveFinished: returns the window to tiling")
  func spaceMoveFinishedReturnsTheWindowToTiling() {
    var model = TilingModel.tiling([1])
    model.movingWindowIDs = [1]

    let effects = model.update(.spaceMoveFinished(1)).effects

    #expect(model.movingWindowIDs.isEmpty)
    #expect(effects == [.readSnapshot(ruleTargets: false)])
    #expect(model.pendingReconcile?.followUps == [.reflowVisibleSpaces])
  }

  @Test("command results: report ignored commands and new values")
  func commandResultsReportIgnoredCommandsAndNewValues() {
    var model = TilingModel.tiling([1, 2, 3], selection: .master)

    #expect(model.update(.command(.setLayout(.dwindle, spaceID: 99))).result == .ignored)
    #expect(
      model.update(.command(.cycleMasterPlacement(.next, spaceID: 10))).result
        == .masterPlacement(.top)
    )
    #expect(model.update(.command(.swapWindowWithMaster(99))).result == .ignored)
    #expect(model.update(.command(.setLayout(.dwindle, spaceID: 10))).result == .done)
    #expect(
      model.update(.command(.changeDwindleSplitRatio(.absolute(0.3), 1))).result == .splitRatio(0.3)
    )
  }
}
