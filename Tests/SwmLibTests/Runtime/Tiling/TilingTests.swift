import AppKit
import CoreGraphics
import SwmCore
import Testing

@testable import SwmLib

@MainActor
@Suite("Tiling")
struct TilingTests {
  @Test(
    "reflow: dwindle moves a split to fit a window that refuses to shrink",
    arguments: [false, true]
  )
  func reflowDwindleMovesASplitToFitAWindowThatRefusesToShrink(animated: Bool) async throws {
    let app = AnimationTestApp(processID: 1)
    app.minimumSizes = [2: CGSize(width: 400, height: 1)]
    let reconciler = makeTestReconciler(app, automaticallySchedule: true)
    reconciler.animationDuration = animated ? 0.03 : 0
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)],
      memberships: [1: [10], 2: [10]],
      frameReconciler: reconciler
    )
    tiling.initialize()
    tiling.setLayout(.dwindle, for: 10)
    tiling.changeSplitRatio(.absolute(0.8), for: 10)
    try await settle(tiling, reconciler)

    #expect(app.frame(for: 1) == CGRect(x: 0, y: 0, width: 600, height: 800))
    #expect(app.frame(for: 2) == CGRect(x: 600, y: 0, width: 400, height: 800))
    #expect(tiling.layoutState(for: 10)?.splitRatio == 0.8)
    let writes = app.writeCount
    for _ in 0..<10 { tiling.reconcileAndReflowVisibleSpaces() }
    #expect(app.writeCount == writes)
  }

  @Test("reflow: master moves its split and stack rows to fit windows that refuse to shrink")
  func reflowMasterMovesItsSplitAndStackRowsToFitWindowsThatRefuseToShrink() async throws {
    let app = AnimationTestApp(processID: 1)
    app.minimumSizes = [1: CGSize(width: 700, height: 1), 3: CGSize(width: 1, height: 500)]
    let reconciler = makeTestReconciler(app, automaticallySchedule: true)
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2), window(id: 3)],
      memberships: [1: [10], 2: [10], 3: [10]],
      frameReconciler: reconciler
    )
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    try await settle(tiling, reconciler)

    #expect(app.frame(for: 1) == CGRect(x: 0, y: 0, width: 700, height: 800))
    #expect(app.frame(for: 2) == CGRect(x: 700, y: 0, width: 300, height: 300))
    #expect(app.frame(for: 3) == CGRect(x: 700, y: 300, width: 300, height: 500))
  }

  @Test(
    "reflow: new commands and closed windows discard obsolete refusal batches",
    arguments: [0, 1, 2, 3]
  )
  func reflowNewCommandsAndClosedWindowsDiscardObsoleteRefusalBatches(mode: Int) async throws {
    let app = AnimationTestApp(processID: 1)
    app.minimumSizes = [2: CGSize(width: 400, height: 1)]
    let reconciler = makeTestReconciler(app)
    var inventory = [window(id: 1), window(id: 2)]
    var membership: [CGWindowID: Set<UInt64>] = [1: [10], 2: [10]]
    var bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let tiling = makeTiling(
      windows: { inventory },
      memberships: { membership },
      displayBounds: { bounds },
      frameReconciler: reconciler
    )
    tiling.initialize()
    tiling.setLayout(.dwindle, for: 10)
    try await waitForAnimation { reconciler.isIdle }
    let writes = app.writeCount
    app.blockNextWrite()
    defer { app.release() }
    tiling.changeSplitRatio(.absolute(0.8), for: 10)
    try await waitForAnimation { app.writeCount > writes }
    if mode == 1 {
      inventory.removeLast()
      membership.removeValue(forKey: 2)
      tiling.reconcileAndReflowVisibleSpaces()
    } else if mode == 2 {
      membership[2] = [11]
      tiling.reconcileAndReflowVisibleSpaces()
    } else if mode == 3 {
      bounds.size.width = 1200
      tiling.reconcileAndReflowVisibleSpaces()
    } else {
      tiling.changeSplitRatio(.absolute(0.5), for: 10)
    }
    app.release()
    try await settle(tiling, reconciler)
    #expect(app.frame(for: 1).width == (mode == 0 ? 500 : mode == 3 ? 800 : 1000))
    if mode == 0 { #expect(app.frame(for: 2).width == 500) }
    let settledWrites = app.writeCount
    for _ in 0..<10 { tiling.reconcileAndReflowVisibleSpaces() }
    #expect(app.writeCount == settledWrites)
  }

  @Test("reflow: dwindle keeps a new split direction when minimum sizes cannot fit")
  func reflowDwindleKeepsANewSplitDirectionWhenMinimumSizesCannotFit() async throws {
    let app = AnimationTestApp(processID: 1)
    let reconciler = makeTestReconciler(app)
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)],
      memberships: [1: [10], 2: [10]],
      frameReconciler: reconciler
    )
    tiling.initialize()
    tiling.setLayout(.dwindle, for: 10)
    try await waitForAnimation { reconciler.isIdle }
    tiling.setSplitDirectionPreservation(true, for: 10)
    tiling.toggleDwindleSplit(for: 1)
    try await waitForAnimation { reconciler.isIdle }
    app.minimumSizes = [1: CGSize(width: 600, height: 1), 2: CGSize(width: 600, height: 1)]
    tiling.toggleDwindleSplit(for: 1)
    try await settle(tiling, reconciler)
    #expect(app.frame(for: 1) == CGRect(x: 0, y: 0, width: 600, height: 800))
    #expect(app.frame(for: 2) == CGRect(x: 500, y: 0, width: 600, height: 800))
    let writes = app.writeCount
    for _ in 0..<10 { tiling.reconcileAndReflowVisibleSpaces() }
    #expect(app.writeCount == writes)
  }

  @Test("reflow: dwindle minimum sizes that exceed the display stop retrying after one refit")
  func reflowDwindleMinimumSizesThatExceedTheDisplayStopRetryingAfterOneRefit() async throws {
    let app = AnimationTestApp(processID: 1)
    app.minimumSizes = [1: CGSize(width: 600, height: 1), 2: CGSize(width: 600, height: 1)]
    let reconciler = makeTestReconciler(app)
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)],
      memberships: [1: [10], 2: [10]],
      frameReconciler: reconciler
    )
    tiling.initialize()
    tiling.setLayout(.dwindle, for: 10)
    try await settle(tiling, reconciler)
    let writes = app.writeCount
    for _ in 0..<10 { tiling.reconcileAndReflowVisibleSpaces() }
    #expect(app.writeCount == writes)
  }

  @Test("animateFrame: one-point moves are not skipped")
  func animateFrameOnePointMovesAreNotSkipped() async throws {
    let app = AnimationTestApp(processID: 1)
    let reconciler = makeTestReconciler(app)
    reconciler.animationDuration = 1
    let target = app.frame.offsetBy(dx: 1, dy: 0)
    #expect(makeTiling(frameReconciler: reconciler).animateFrame(target, for: 1))
    try await waitForAnimation { reconciler.isAnimating(1) }
    reconciler.advanceAnimations(at: .now.advanced(by: .seconds(2)))
    try await waitForAnimation { reconciler.isIdle }
    #expect(app.frame == target)
  }

  @Test(
    "animateFrame: disabled animation and Reduce Motion use the synchronous fallback",
    arguments: [false, true]
  )
  func animateFrameDisabledAnimationAndReduceMotionUseTheSynchronousFallback(reduceMotion: Bool) {
    let app = AnimationTestApp(processID: 1)
    let reconciler = makeTestReconciler(app, reduceMotion: { reduceMotion })
    reconciler.animationDuration = reduceMotion ? 1 : 0
    let tiling = makeTiling(frameReconciler: reconciler)
    #expect(!tiling.animateFrame(CGRect(x: 100, y: 0, width: 100, height: 100), for: 1))
    #expect(reconciler.isIdle)
    #expect(app.writeCount == 0)
  }

  @Test(
    "cancelAnimation: tiling changes discard old destinations",
    arguments: ["window-float", "space-float", "all-float", "membership", "direct-command"]
  )
  func cancelAnimationTilingChangesDiscardOldDestinations(change: String) async throws {
    let app = AnimationTestApp(processID: 1)
    var memberships: [CGWindowID: Set<UInt64>] = [1: [10]]
    let reconciler = makeTestReconciler(app)
    let tiling = makeTiling(
      windows: { [window(id: 1)] },
      memberships: { memberships },
      frameReconciler: reconciler
    )
    tiling.initialize()
    reconciler.animationDuration = 1
    let start = ContinuousClock.now.advanced(by: .seconds(10))
    reconciler.apply([1: animationFrame(100)], at: start)
    try await waitForAnimation { reconciler.isAnimating(1) }
    reconciler.advanceAnimations(at: start.advanced(by: .milliseconds(500)))
    try await waitForAnimation { app.writeCount == 1 }

    switch change {
    case "window-float": #expect(tiling.setWindowLayout(.float, for: 1))
    case "space-float": #expect(tiling.setLayout(.float, for: 10))
    case "all-float": tiling.setLayoutForSpaces(.float)
    case "membership":
      memberships = [1: [11]]
      tiling.reconcileAndReflowVisibleSpaces()
    default: tiling.cancelAnimation(for: 1)
    }
    let stoppedFrame = app.frame
    reconciler.advanceAnimations(at: start.advanced(by: .seconds(1)))
    #expect(reconciler.isIdle)
    #expect(app.frame == stoppedFrame)
    #expect(app.writeCount == 1)
    #expect(!reconciler.shouldSuppressNotification(for: 1))
  }

  @Test("reconcile: preserves layouts through unavailable topology and recovers by polling")
  func reconcilePreservesLayoutsThroughUnavailableTopologyAndRecoversByPolling() async throws {
    let activeSpaceID: UInt64? = 10
    var candidates = [window(id: 1), window(id: 2), window(id: 3)]
    let complete = SpaceTopology(
      spacesByID: [10: SpaceTopologyDescriptor(id: 10, displayID: "display", type: .normal)],
      visibleSpaceIDByDisplayID: ["display": 10],
      spaceIDsByWindowID: [1: [10], 2: [10], 3: [10], 4: [10]],
      displaysByID: [
        "display": SpaceTopologyDisplay(visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800))
      ]
    )
    var topology: SpaceTopology? = complete
    let app = AnimationTestApp(processID: 1)
    var placements = 0
    let reconciler = makeTestReconciler(app)
    let tiling = Tiling(
      platform: FakePlatform(
        snapshot: { TilingReconciliationSnapshot(windows: candidates, topology: topology) },
        activeSpaceID: activeSpaceID,
        windowSpaceMembership: { complete.spaceIDsByWindowID },
        rulePlacement: { _, _, _, _ in
          placements += 1
          return .applied
        }
      ).platform(frames: reconciler)
    )
    tiling.send(
      .setPadding(
        SpacePadding(top: 10, bottom: 20, left: 30, right: 40),
        sides: Set(PaddingSide.allCases),
        spaceID: 10
      )
    )
    tiling.send(.setGap(14, spaceID: 10))
    let settings = tiling.model.spaceSettings.settings(for: 10)
    tiling.initialize()
    #expect(tiling.setLayout(.master, for: 10))
    #expect(tiling.swapWindowInOrder(1, in: .next))
    #expect(tiling.changeMasterRatio(.absolute(0.65), for: 10))
    #expect(tiling.setWindowLayout(.float, for: 3))
    tiling.windowDidFocus(2)
    let plan = tiling.layoutPlan(for: layoutID(10))
    guard let planFrames = plan else {
      Issue.record("expected a master layout plan")
      return
    }
    let expectedFrame = try #require(planFrames[2])
    try await waitForAnimation { reconciler.isIdle }
    reconciler.animationDuration = 1
    reconciler.apply([1: CGRect(x: 100, y: 100, width: 100, height: 100)])
    try await waitForAnimation { reconciler.isAnimating(1) }
    topology = nil
    tiling.reconcileAndReflowVisibleSpaces()
    #expect(!reconciler.isAnimating(1))
    let stoppedWrites = app.writeCount
    #expect(tiling.model.spaceSettings.settings(for: 10) == settings)
    #expect(tiling.layoutPlan(for: layoutID(10)) == nil)
    try tiling.addRule(WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"]))
    let handler = ConfigCommandHandler(
      windows: Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil),
      tiling: tiling
    )
    let response = handler.dispatch(
      id: "gap",
      command: .gap(scope: .currentSpace, .absolute(20))
    )
    #expect(response.ok)
    #expect(tiling.model.spaceSettings.settings(for: 10).gap == 20)
    tiling.setMasterPlacementForAllSpaces(.left)
    #expect(reconciler.isIdle)
    #expect(app.writeCount == stoppedWrites)
    #expect(placements == 0)
    tiling.send(.setGap(14, spaceID: 10))
    #expect(app.writeCount == stoppedWrites)
    reconciler.animationDuration = 0
    app.setFrame(.zero, for: 2)
    topology = complete
    try await waitForAnimation { app.frame(for: 2) == expectedFrame }
    #expect(tiling.layoutPlan(for: layoutID(10)) == plan)
    #expect(tiling.model.spaceSettings.settings(for: 10) == settings)
    #expect(placements == 1)
    #expect(tiling.cycledWindowID(from: 1, in: .next) == 2)
    candidates.append(window(id: 4))
    tiling.reconcile()
    #expect(tiling.cycledWindowID(from: 2, in: .next) == 4)
    #expect(tiling.setLayout(.dwindle, for: 10))
    #expect(tiling.setSplitDirectionPreservation(true, for: 10))
    #expect(tiling.changeDwindleSplitRatio(.absolute(0.7), for: 4) != nil)
    #expect(tiling.toggleDwindleSplit(for: 4))
    let splitPlan = tiling.layoutPlan(for: layoutID(10))
    topology = nil
    tiling.reconcileAndReflowVisibleSpaces()
    topology = complete
    tiling.reconcile()
    #expect(tiling.layoutPlan(for: layoutID(10)) == splitPlan)
    topology = SpaceTopology(
      spacesByID: [:],
      visibleSpaceIDByDisplayID: [:],
      spaceIDsByWindowID: [:],
      displaysByID: [:]
    )
    tiling.reconcile()
    #expect(tiling.layoutPlan(for: layoutID(10)) == nil)
    #expect(tiling.model.spaceSettings.settings(for: 10) == .defaults)
  }

  @Test("reconcile: retains pending window relationships after a placement's topology read fails")
  func reconcileRetainsPendingWindowRelationshipsAfterAPlacementsTopologyReadFails() throws {
    var memberships: [CGWindowID: Set<UInt64>] = [1: [10], 2: [10]]
    var available = true
    let tiling = Tiling(
      platform: FakePlatform(
        snapshot: {
          TilingReconciliationSnapshot(
            windows: [window(id: 1), window(id: 2)],
            topology: available
              ? SpaceTopology(
                spacesByID: [
                  10: SpaceTopologyDescriptor(id: 10, displayID: "display", type: .normal)
                ],
                visibleSpaceIDByDisplayID: ["display": 10],
                spaceIDsByWindowID: memberships,
                displaysByID: [
                  "display": SpaceTopologyDisplay(
                    visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
                  )
                ]
              ) : nil
          )
        },
        activeSpaceID: 10,
        rulePlacement: { _, id, _, _ in
          available = false
          memberships[id] = []
          return .applied
        },
        ruleDisplayIDs: { ["display"] }
      ).platform()
    )
    tiling.initialize()
    #expect(tiling.setLayout(.dwindle, for: 10))
    #expect(tiling.swapWindowInOrder(1, in: .next))
    try tiling.addRule(WindowRule.parse(arguments: ["display=1"]))
    #expect(tiling.layoutPlan(for: layoutID(10)) == nil)
    available = true
    tiling.reconcile()
    #expect(tiling.changeDwindleSplitRatio(.absolute(0.7), for: 1) == 0.7)
    memberships = [1: [10], 2: [10]]
    tiling.reconcile()
    #expect(
      tiling.layoutPlan(for: layoutID(10))
        == [
          2: CGRect(x: 0, y: 0, width: 300, height: 800),
          1: CGRect(x: 300, y: 0, width: 700, height: 800),
        ]
    )
  }

  @Test("reconcile: keeps master order through failed Accessibility reads and recovers by polling")
  func reconcileKeepsMasterOrderThroughFailedAccessibilityReadsAndRecoversByPolling()
    async throws
  {
    var readsFail = false
    let tiling = makeTiling(
      windows: {
        [
          window(id: 1),
          readsFail
            ? TilingWindowSnapshot(
              id: 2,
              displayID: "display",
              subrole: nil,
              isMinimized: false,
              isMovable: false,
              isResizable: false,
              hasUnavailableFacts: true
            ) : window(id: 2),
        ]
      },
      memberships: { [1: [10], 2: [10]] }
    )
    tiling.initialize()
    #expect(tiling.setLayout(.master, for: 10))
    #expect(tiling.swapWindowWithMaster(2))
    let promoted: [CGWindowID: CGRect]? = [
      2: CGRect(x: 0, y: 0, width: 500, height: 800),
      1: CGRect(x: 500, y: 0, width: 500, height: 800),
    ]
    #expect(tiling.layoutPlan(for: layoutID(10)) == promoted)

    readsFail = true
    tiling.reconcile()
    #expect(
      tiling.layoutPlan(for: layoutID(10))
        == [1: CGRect(x: 0, y: 0, width: 1_000, height: 800)]
    )

    readsFail = false
    try await waitForAnimation { tiling.layoutPlan(for: layoutID(10)) == promoted }
  }

  @Test("reconcile: applies deferred placement after interaction ends")
  func reconcileAppliesDeferredPlacementAfterInteractionEnds() throws {
    let reconciler = makeTestReconciler(AnimationTestApp(processID: 1))
    var placements = 0
    let tiling = makeTiling(
      frameReconciler: reconciler,
      rulePlacement: { _, _, _, _ in
        placements += 1
        return .applied
      }
    )
    tiling.initialize()
    reconciler.onInteractionEnded = { [weak tiling] in tiling?.reconcileAndReflowVisibleSpaces() }
    reconciler.beginInteraction(for: 1)
    try tiling.addRule(WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"]))
    #expect(tiling.isInteractingWithWindow(1))
    #expect(placements == 0)
    reconciler.endInteractions()
    #expect(!tiling.isInteractingWithWindow(1))
    #expect(placements == 1)
  }

  @Test("reconcile: applies placement once per matching action change and window lifetime")
  func reconcileAppliesPlacementOncePerMatchingActionChangeAndWindowLifetime() throws {
    var candidate = window(id: 1)
    candidate.title = "Projects"
    var candidates = [candidate]
    var placements = [WindowRulePlacement]()
    let tiling = makeTiling(
      windows: { candidates },
      memberships: { [1: [10]] },
      rulePlacement: { placement, _, _, _ in
        placements.append(placement)
        return .applied
      }
    )
    try tiling.addRule(
      WindowRule.parse(arguments: ["label=grid", "title=^Projects$", "grid=2:1:1:0:1:1"])
    )
    #expect(placements.count == 1)
    tiling.reconcile()
    tiling.windowFrameDidChange(1)
    #expect(placements.count == 1)
    try tiling.addRule(WindowRule.parse(arguments: ["label=override", "grid=1:1:0:0:1:1"]))
    #expect(placements.count == 2)
    try tiling.removeRule(selector: "override")
    #expect(placements.count == 3)
    candidates[0].title = "Other"
    tiling.reconcile()
    #expect(placements.count == 3)
    candidates[0].title = "Projects"
    tiling.reconcile()
    #expect(placements.count == 4)
    candidates = []
    tiling.reconcile()
    candidates = [candidate]
    tiling.reconcile()
    #expect(placements.count == 5)
    try tiling.removeRule(selector: "grid")
    #expect(placements.count == 5)
  }

  @Test("reconcile: defers grids until floating and transfers tiled windows")
  func reconcileDefersGridsUntilFloatingAndTransfersTiledWindows() throws {
    var placements = [WindowRulePlacement]()
    let tiling = makeTiling(rulePlacement: { placement, _, _, _ in
      placements.append(placement)
      return .applied
    })
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    try tiling.addRule(WindowRule.parse(arguments: ["grid=2:1:1:0:1:1", "display=1"]))
    #expect(placements == [WindowRulePlacement(display: .index(1))])
    try tiling.addRule(WindowRule.parse(arguments: ["manage=off"]))
    #expect(placements.count == 2)
    #expect(placements.last?.grid != nil)
    tiling.reconcile()
    #expect(placements.count == 2)
    #expect(tiling.setWindowLayout(.tile, for: 1))
    try tiling.addRule(WindowRule.parse(arguments: ["grid=1:1:0:0:1:1"]))
    #expect(placements.count == 2)
    #expect(placements.last?.display == nil)
  }

  @Test(
    "reconcile: applies a deferred grid once when its window or layout becomes floating",
    arguments: ["window", "space", "global"]
  )
  func reconcileAppliesADeferredGridOnceWhenItsWindowOrLayoutBecomesFloating(
    transition: String
  ) throws {
    var placements = [WindowRulePlacement]()
    let tiling = makeTiling(rulePlacement: { placement, _, _, _ in
      placements.append(placement)
      return .applied
    })
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    try tiling.addRule(WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"]))
    #expect(placements.isEmpty)
    switch transition {
    case "window": #expect(tiling.setWindowLayout(.float, for: 1))
    case "space": #expect(tiling.setLayout(.float, for: 10))
    default: tiling.setLayoutForSpaces(.float)
    }
    #expect(placements.count == 1)
    #expect(placements.last?.grid != nil)
    tiling.windowFrameDidChange(1)
    tiling.reconcile()
    #expect(placements.count == 1)
  }

  @Test("reconcile: moves matching windows to a rule's Space once, outside the source layout")
  func reconcileMovesMatchingWindowsToARulesSpaceOnceOutsideTheSourceLayout() async throws {
    var mover = window(id: 2)
    mover.app = "Mover"
    var memberships: [CGWindowID: Set<UInt64>] = [1: [10], 2: [10]]
    var moves = [(CGWindowID, Int)]()
    let tiling = makeSpaceRuleTiling(
      windows: [window(id: 1), mover],
      memberships: { memberships },
      move: { id, index in
        moves.append((id, index))
        memberships[id] = [11]
      }
    )
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    tiling.setLayout(.master, for: 11)
    #expect(tiling.isWindowTiled(2))
    try tiling.addRule(WindowRule.parse(arguments: ["app=^Mover$", "space=2"]))
    #expect(!tiling.isWindowTiled(2))
    #expect(
      tiling.layoutPlan(for: layoutID(10))
        == [1: CGRect(x: 0, y: 0, width: 1_000, height: 800)]
    )
    await tiling.waitForRuleSpaceMoves()
    #expect(moves.map(\.0) == [2])
    #expect(moves.map(\.1) == [2])
    #expect(tiling.isWindowTiled(2))
    memberships[2] = [10]
    tiling.reconcileAndReflowVisibleSpaces()
    await tiling.waitForRuleSpaceMoves()
    #expect(moves.count == 1)
    #expect(tiling.isWindowTiled(2))
  }

  @Test("reconcile: skips, defers, and stops retrying rule Space moves")
  func reconcileSkipsDefersAndStopsRetryingRuleSpaceMoves() async throws {
    var spaceIDs: [UInt64] = [10, 11, 12]
    var moves = 0
    let tiling = makeSpaceRuleTiling(
      windows: [window(id: 1)],
      memberships: { [1: [10]] },
      spaceIDs: { spaceIDs },
      move: { _, _ in
        moves += 1
        throw IPCCommandError.internalError("move failed")
      }
    )
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    try tiling.addRule(WindowRule.parse(arguments: ["label=current", "space=1"]))
    #expect(moves == 0)
    #expect(tiling.isWindowTiled(1))
    try tiling.addRule(WindowRule.parse(arguments: ["label=fullscreen", "space=3"]))
    try tiling.addRule(WindowRule.parse(arguments: ["label=missing", "space=4"]))
    #expect(moves == 0)
    spaceIDs.append(11)
    tiling.reconcile()
    await tiling.waitForRuleSpaceMoves()
    #expect(moves == 1)
    #expect(tiling.isWindowTiled(1))
    tiling.reconcile()
    await tiling.waitForRuleSpaceMoves()
    #expect(moves == 1)
  }

  @Test("reconcile: refreshes transfer membership and grids floating destinations")
  func reconcileRefreshesTransferMembershipAndGridsFloatingDestinations() throws {
    var currentDisplay = "left"
    var currentSpace: UInt64 = 10
    var displayIDs = ["left"]
    var placements = [WindowRulePlacement]()
    let tiling = Tiling(
      platform: FakePlatform(
        snapshot: {
          TilingReconciliationSnapshot(
            windows: [window(id: 1, displayID: currentDisplay), window(id: 2, displayID: "left")],
            topology: SpaceTopology(
              spacesByID: [
                10: SpaceTopologyDescriptor(id: 10, displayID: "left", type: .normal),
                11: SpaceTopologyDescriptor(id: 11, displayID: "right", type: .normal),
              ],
              visibleSpaceIDByDisplayID: ["left": 10, "right": 11],
              spaceIDsByWindowID: [1: [currentSpace], 2: [10]],
              displaysByID: [
                "left": SpaceTopologyDisplay(
                  visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
                ),
                "right": SpaceTopologyDisplay(
                  visibleFrame: CGRect(x: 1_000, y: 0, width: 1_000, height: 800)
                ),
              ]
            )
          )
        },
        rulePlacement: { placement, id, destination, _ in
          if id == 1 {
            #expect(destination == layoutID(11, displayID: "right"))
            placements.append(placement)
            if placement.display != nil {
              currentDisplay = "right"
              currentSpace = 11
            }
          }
          return .applied
        },
        ruleDisplayIDs: { displayIDs }
      ).platform()
    )
    tiling.initialize()
    tiling.setLayout(.master, for: 11)
    try tiling.addRule(WindowRule.parse(arguments: ["display=2", "grid=2:1:1:0:1:1"]))
    #expect(placements.isEmpty)
    displayIDs.append("right")
    tiling.reconcileAndReflowVisibleSpaces()
    #expect(placements == [WindowRulePlacement(display: .index(2))])
    #expect(
      tiling.layoutPlan(for: layoutID(11, displayID: "right"))
        == [
          1: CGRect(x: 1_000, y: 0, width: 1_000, height: 800)
        ]
    )
    tiling.setLayout(.master, for: 10)
    #expect(
      tiling.layoutPlan(for: layoutID(10, displayID: "left"))
        == [
          2: CGRect(x: 0, y: 0, width: 1_000, height: 800)
        ]
    )
    try tiling.addRule(WindowRule.parse(arguments: ["manage=off"]))
    #expect(placements.count == 2)
    #expect(placements.last?.grid != nil)
    #expect(placements.last?.display == nil)
    currentDisplay = "left"
    currentSpace = 10
    tiling.reconcile()
    #expect(placements.count == 2)
  }

  @Test("reconcile: defers a previous grid after transfer to a tiled layout")
  func reconcileDefersAPreviousGridAfterTransferToATiledLayout() throws {
    var placements = [WindowRulePlacement]()
    let tiling = makeTiling(rulePlacement: { placement, _, _, _ in
      placements.append(placement)
      return .applied
    })
    try tiling.addRule(WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"]))
    #expect(placements.count == 1)
    tiling.setLayout(.master, for: 10)
    try tiling.addRule(WindowRule.parse(arguments: ["display=1"]))
    #expect(placements.count == 2)
    #expect(placements.last?.grid == nil)
    try tiling.addRule(WindowRule.parse(arguments: ["manage=off"]))
    #expect(placements.count == 3)
    #expect(placements.last?.grid != nil)
    #expect(placements.last?.display == nil)
  }

  @Test("reconcile: applies rules before layout after creation and title changes")
  func reconcileAppliesRulesBeforeLayoutAfterCreationAndTitleChanges() async throws {
    var candidates = [window(id: 1)]
    let tiling = makeTiling(windows: { candidates }, memberships: { [1: [10], 2: [10], 3: [10]] })
    try tiling.addRule(WindowRule.parse(arguments: ["title=^Preferences$", "manage=off"]))
    tiling.setLayout(.dwindle, for: 10)
    var preferences = window(id: 2)
    preferences.title = "Preferences"
    candidates.append(preferences)
    tiling.reconcile()
    #expect(
      tiling.layoutPlan(for: layoutID(10))
        == [
          1: CGRect(x: 0, y: 0, width: 1_000, height: 800)
        ]
    )
    candidates[1].title = "Document"
    WindowLifecycleHandler(
      windows: Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil),
      tiling: tiling
    )
    .handle(.titleChanged(2))
    await tiling.waitForScheduledReconcile()
    #expect(tiling.cycledWindowID(from: 1, in: .next) == 2)
    candidates.append(window(id: 3, isResizable: false))
    try tiling.addRule(WindowRule.parse(arguments: ["manage=on"]))
    #expect(!tiling.setWindowLayout(.tile, for: 3))
    #expect(tiling.cycledWindowID(from: 2, in: .next) == 1)
  }

  @Test("addRule: cancels animation before synchronous placement")
  func addRuleCancelsAnimationBeforeSynchronousPlacement() async throws {
    let reconciler = makeTestReconciler(AnimationTestApp(processID: 1))
    var placed = false
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)],
      memberships: [1: [10], 2: [10]],
      frameReconciler: reconciler,
      rulePlacement: { _, id, _, _ in
        #expect(!reconciler.isAnimating(id))
        placed = true
        return .applied
      }
    )
    tiling.initialize()
    reconciler.animationDuration = 1
    reconciler.apply([1: CGRect(x: 100, y: 0, width: 100, height: 100)])
    try await waitForAnimation { reconciler.isAnimating(1) }
    try tiling.addRule(WindowRule.parse(arguments: ["grid=2:1:1:0:1:1"]))
    #expect(placed)
    reconciler.cancelAnimations()
  }

  @Test("swapWindow: exchanges complete frames in a floating layout")
  func swapWindowExchangesCompleteFramesInAFloatingLayout() async throws {
    let left = CGRect(x: 0, y: 0, width: 400, height: 300)
    let right = CGRect(x: 500, y: 100, width: 300, height: 200)
    let app = AnimationTestApp(processID: 1)
    app.setFrame(left, for: 1)
    app.setFrame(right, for: 2)
    let frameReconciler = makeTestReconciler(app)
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)],
      memberships: [1: [10], 2: [10]],
      frameReconciler: frameReconciler
    )
    tiling.initialize()

    #expect(tiling.swapWindow(1, in: .right))
    try await waitForAnimation { frameReconciler.isIdle }
    #expect(app.frame(for: 1) == right)
    #expect(app.frame(for: 2) == left)
    #expect(tiling.swapWindow(1, in: .right) == false)
  }

  @Test("windowFrameDidChange: suppresses failed settlement feedback")
  func windowFrameDidChangeSuppressesFailedSettlementFeedback() async throws {
    let app = AnimationTestApp(processID: 1)
    app.clampWrites = true
    let reconciler = makeTestReconciler(app)
    var snapshots = 0
    let tiling = makeTiling(
      windows: {
        snapshots += 1
        return [window(id: 1)]
      },
      memberships: { [1: [10]] },
      frameReconciler: reconciler
    )
    tiling.initialize()
    let before = snapshots
    reconciler.apply([1: animationFrame(100)])
    try await waitForAnimation { reconciler.isIdle }
    for _ in 0..<10 { tiling.windowFrameDidChange(1) }
    #expect(snapshots == before)
    #expect(app.writeCount == 2)
  }

  @Test(
    "windowFrameDidChange: paired completion notifications do not rescan or cancel other windows"
  )
  func windowFrameDidChangePairedCompletionNotificationsDoNotRescanOrCancelOtherWindows()
    async throws
  {
    let firstTarget = CGRect(x: 500, y: 100, width: 300, height: 200)
    let secondTarget = CGRect(x: 0, y: 0, width: 400, height: 300)
    let app = AnimationTestApp(processID: 1)
    app.setFrame(secondTarget, for: 1)
    app.setFrame(firstTarget, for: 2)
    var snapshots = 0
    let reconciler = makeTestReconciler(app)
    let tiling = makeTiling(
      windows: {
        snapshots += 1
        return [window(id: 1), window(id: 2)]
      },
      memberships: { [1: [10], 2: [10]] },
      frameReconciler: reconciler
    )
    tiling.initialize()
    let initialSnapshots = snapshots
    let start = ContinuousClock.now.advanced(by: .seconds(10))
    reconciler.animationDuration = 0.18
    reconciler.apply([1: firstTarget], at: start)
    reconciler.animationDuration = 0.3
    reconciler.apply([2: secondTarget], at: start)
    try await waitForAnimation { reconciler.isAnimating(1) && reconciler.isAnimating(2) }
    reconciler.advanceAnimations(at: start.advanced(by: .milliseconds(180)))
    try await waitForAnimation { app.frame(for: 1) == firstTarget }

    tiling.windowFrameDidChange(1)
    tiling.windowFrameDidChange(1)
    tiling.windowFrameDidChange(1)

    #expect(snapshots == initialSnapshots)
    #expect(reconciler.frames(for: [2])[2] == secondTarget)
    reconciler.advanceAnimations(at: start.advanced(by: .milliseconds(300)))
    try await waitForAnimation { reconciler.isIdle }
    #expect(app.frame(for: 2) == secondTarget)

    app.setFrame(firstTarget.offsetBy(dx: 50, dy: 0), for: 1)
    tiling.windowFrameDidChange(1)
    await tiling.waitForScheduledReconcile()
    #expect(snapshots == initialSnapshots + 1)
  }

  @Test("windowFrameDidChange: coalesces a burst of external changes into one reconcile")
  func windowFrameDidChangeCoalescesABurstOfExternalChangesIntoOneReconcile() async {
    var snapshots = 0
    let tiling = makeTiling(
      windows: {
        snapshots += 1
        return [window(id: 1), window(id: 2)]
      },
      memberships: { [1: [10], 2: [10]] }
    )
    tiling.initialize()
    let initialSnapshots = snapshots

    for _ in 0..<20 {
      tiling.windowFrameDidChange(1)
      tiling.windowFrameDidChange(2)
    }
    #expect(snapshots == initialSnapshots)
    await tiling.waitForScheduledReconcile()
    #expect(snapshots == initialSnapshots + 1)

    tiling.windowFrameDidChange(1)
    tiling.reconcileAndReflowVisibleSpaces()
    await tiling.waitForScheduledReconcile()
    #expect(snapshots == initialSnapshots + 2)
  }

  @Test("windowTitleDidChange: reconciles only when a title rule changes the window's actions")
  func windowTitleDidChangeReconcilesOnlyWhenATitleRuleChangesTheWindowsActions() async throws {
    var candidate = window(id: 1)
    candidate.title = "Document"
    var snapshots = 0
    let tiling = makeTiling(
      windows: {
        snapshots += 1
        return [candidate]
      },
      memberships: { [1: [10]] }
    )
    try tiling.addRule(WindowRule.parse(arguments: ["app=^Notes$", "manage=off"]))
    var before = snapshots
    tiling.windowTitleDidChange(1)
    await tiling.waitForScheduledReconcile()
    #expect(snapshots == before)

    try tiling.addRule(WindowRule.parse(arguments: ["title=^Preferences$", "manage=off"]))
    candidate.title = "Other document"
    before = snapshots
    tiling.windowTitleDidChange(1)
    await tiling.waitForScheduledReconcile()
    #expect(snapshots == before + 1)

    candidate.title = "Preferences"
    before = snapshots
    tiling.windowTitleDidChange(1)
    await tiling.waitForScheduledReconcile()
    #expect(snapshots == before + 2)
    #expect(!tiling.isWindowTiled(1))
  }

  @Test("membership polling: reflows without lifecycle events")
  func membershipPollingReflowsWithoutLifecycleEvents() async throws {
    let windows = [window(id: 1), window(id: 2), window(id: 3)]
    var memberships: [CGWindowID: Set<UInt64>] = [1: [10], 2: [10], 3: [11]]
    let app = AnimationTestApp(processID: 1)
    let frameReconciler = makeTestReconciler(app)
    let tiling = makeTiling(
      windows: { windows },
      memberships: { memberships },
      frameReconciler: frameReconciler
    )
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    tiling.windowFrameDidChange(2)

    app.setFrame(CGRect(x: 100, y: 100, width: 300, height: 300), for: 3)
    memberships[2] = [11]
    memberships[3] = [10]
    try await waitForAnimation { app.frame(for: 3).origin.x == 500 }

    #expect(
      tiling.layoutPlan(for: layoutID(10))
        == [
          1: CGRect(x: 0, y: 0, width: 500, height: 800),
          3: CGRect(x: 500, y: 0, width: 500, height: 800),
        ]
    )
    #expect(app.frame(for: 3) == CGRect(x: 500, y: 0, width: 500, height: 800))
  }

  @Test("membership polling: stops when the poll's own reconcile removes the last tiled layout")
  func membershipPollingStopsWhenThePollsOwnReconcileRemovesTheLastTiledLayout() {
    var spaceExists = true
    var memberships: [CGWindowID: Set<UInt64>] = [1: [10]]
    let platform = FakePlatform(
      snapshot: {
        TilingReconciliationSnapshot(
          windows: [window(id: 1)],
          topology: SpaceTopology(
            spacesByID: spaceExists
              ? [10: SpaceTopologyDescriptor(id: 10, displayID: "display", type: .normal)] : [:],
            visibleSpaceIDByDisplayID: spaceExists ? ["display": 10] : [:],
            spaceIDsByWindowID: memberships,
            displaysByID: [
              "display": SpaceTopologyDisplay(
                visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
              )
            ]
          )
        )
      },
      windowSpaceMembership: { memberships }
    )
    let tiling = Tiling(platform: platform.platform())
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    #expect(tiling.timers[.membershipPoll] != nil)

    spaceExists = false
    memberships = [1: []]
    tiling.send(.timerFired(.membershipPoll))

    #expect(tiling.layoutState(for: 10) == nil)
    #expect(!tiling.model.scheduledTimers.contains(.membershipPoll))
    #expect(tiling.timers[.membershipPoll] == nil)
  }
}

@MainActor
private func makeSpaceRuleTiling(
  windows: [TilingWindowSnapshot],
  memberships: @escaping () -> [CGWindowID: Set<UInt64>],
  spaceIDs: @escaping () -> [UInt64] = { [10, 11, 12] },
  move: @escaping (CGWindowID, Int) async throws -> Void
) -> Tiling {
  Tiling(
    platform: FakePlatform(
      snapshot: {
        TilingReconciliationSnapshot(
          windows: windows,
          topology: SpaceTopology(
            spacesByID: [
              10: SpaceTopologyDescriptor(id: 10, displayID: "display", type: .normal),
              11: SpaceTopologyDescriptor(id: 11, displayID: "display", type: .normal),
              12: SpaceTopologyDescriptor(id: 12, displayID: "display", type: .fullscreen),
            ],
            visibleSpaceIDByDisplayID: ["display": 10],
            spaceIDsByWindowID: memberships(),
            displaysByID: [
              "display": SpaceTopologyDisplay(
                visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 800)
              )
            ]
          )
        )
      },
      windowSpaceMembership: memberships,
      rulePlacement: { _, _, _, _ in .applied },
      ruleDisplayIDs: { ["display"] },
      ruleSpaceIDs: spaceIDs,
      ruleSpaceMove: move
    ).platform()
  )
}

@MainActor
private func settle(_ tiling: Tiling, _ reconciler: WindowFrameReconciler) async throws {
  try await waitForAnimation { reconciler.isIdle }
  await tiling.waitForScheduledReconcile()
  try await waitForAnimation { reconciler.isIdle }
}
