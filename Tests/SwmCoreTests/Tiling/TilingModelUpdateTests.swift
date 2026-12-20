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

    #expect(requested == [.readSnapshot(ruleTargets: [])])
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
      #expect(finished == [.readSnapshot(ruleTargets: [])])
      let refreshed = model.update(.snapshot(snapshot)).effects
      #expect(refreshed.last == .reconciled(liveWindowIDs: [1]))
      #expect(model.pendingReconcile == nil)
      #expect(!model.windows[1]!.ruleMoved)
    }
  }

  @Test("reconcile: a request while one is pending joins it")
  func reconcileARequestWhileOneIsPendingJoinsIt() {
    var model = TilingModel.tiling([1, 2], selection: .master)
    model.scheduledTimers = [.membershipPoll]
    let snapshot = TilingSnapshot(
      windows: [window(id: 1), window(id: 2)], topology: model.topology)

    let first = model.update(.command(.reconcile(reflow: false))).effects
    let second = model.update(.command(.reconcile(reflow: true))).effects
    let finished = model.update(.snapshot(snapshot)).effects

    #expect(first == [.readSnapshot(ruleTargets: [])])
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
    let spaces = model.update(.command(.reconcile(reflow: false))).effects
    model.pendingReconcile = nil
    model.rules.append(try WindowRule.parse(arguments: ["display=1"]))
    let both = model.update(.command(.reconcile(reflow: false))).effects

    #expect(plain == [.readSnapshot(ruleTargets: [])])
    #expect(spaces == [.readSnapshot(ruleTargets: .spaces)])
    #expect(both == [.readSnapshot(ruleTargets: [.spaces, .displays])])
  }

  @Test("spaceMoveFinished: returns the window to tiling")
  func spaceMoveFinishedReturnsTheWindowToTiling() {
    var model = TilingModel.tiling([1])
    model.movingWindowIDs = [1]

    let effects = model.update(.spaceMoveFinished(1)).effects

    #expect(model.movingWindowIDs.isEmpty)
    #expect(effects == [.readSnapshot(ruleTargets: [])])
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

  @Test("membership polling: runs only while a layout other than float is in use")
  func membershipPollingRunsOnlyWhileALayoutOtherThanFloatIsInUse() {
    var model = TilingModel.tiling([1, 2])

    let floating = model.update(.command(.reflow(spaceID: nil))).effects
    let tiled = model.update(.command(.setLayout(.master, spaceID: 10))).effects
    let fired = model.update(.timerFired(.membershipPoll)).effects
    let floated = model.update(.command(.setLayout(.float, spaceID: nil))).effects

    #expect(floating.isEmpty)
    #expect(tiled.last == .schedule(.membershipPoll, after: .milliseconds(250)))
    #expect(fired == [.readMembership, .schedule(.membershipPoll, after: .milliseconds(250))])
    #expect(floated.contains(.cancel(.membershipPoll)))
    #expect(!model.scheduledTimers.contains(.membershipPoll))
  }

  @Test("membershipRead: reconciles when a window changed Spaces")
  func membershipReadReconcilesWhenAWindowChangedSpaces() {
    var model = TilingModel.tiling([1, 2])

    let unchanged = model.update(.membershipRead([1: [10], 2: [10]])).effects
    let changed = model.update(.membershipRead([1: [11], 2: [10]])).effects

    #expect(unchanged.isEmpty)
    #expect(
      changed == [
        .logWindow("window space membership changed", 1), .readSnapshot(ruleTargets: []),
      ]
    )
    #expect(model.pendingReconcile?.followUps == [.reflowVisibleSpaces])
  }

  @Test("factsRead: reconciles once a window's Accessibility facts recover")
  func factsReadReconcilesOnceAWindowsAccessibilityFactsRecover() {
    var model = TilingModel.tiling([1, 2])
    model.windows[1]?.factsUnavailable = true

    let due = model.update(.membershipRead([1: [10], 2: [10]])).effects
    let still = model.update(.factsRead(stillUnavailable: [1], checked: [1])).effects
    let recovered = model.update(.factsRead(stillUnavailable: [], checked: [1])).effects

    #expect(due == [.readFacts([1])])
    #expect(still.isEmpty)
    #expect(
      recovered == [
        .log("window accessibility facts available id: 1", level: .debug),
        .readSnapshot(ruleTargets: []),
      ]
    )
  }

  @Test("scheduled reconcile: coalesces window events and yields to a direct reconcile")
  func scheduledReconcileCoalescesWindowEventsAndYieldsToADirectReconcile() {
    var model = TilingModel.tiling([1, 2])

    let first = model.update(.windowFrameChanged(1)).effects
    let second = model.update(.windowFrameChanged(2)).effects
    let direct = model.update(.command(.reconcile(reflow: true))).effects

    #expect(first == [.schedule(.reconcile, after: .zero)])
    #expect(second.isEmpty)
    #expect(direct == [.cancel(.reconcile), .readSnapshot(ruleTargets: [])])
    #expect(model.update(.timerFired(.reconcile)).effects.isEmpty)
  }
}
