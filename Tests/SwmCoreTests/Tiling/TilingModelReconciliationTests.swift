import CoreGraphics
import Testing

@testable import SwmCore

@Suite("TilingModel reconciliation")
struct TilingModelReconciliationTests {
  private static let left = CGRect(x: 0, y: 0, width: 500, height: 800)
  private static let right = CGRect(x: 500, y: 0, width: 500, height: 800)
  private static let full = CGRect(x: 0, y: 0, width: 1_000, height: 800)

  private static func stopsAnimating(_ windowID: CGWindowID, _ effects: [TilingEffect]) -> Bool {
    effects.contains {
      switch $0 {
      case .cancelAllAnimations: true
      case .cancelAnimations(let windowIDs): windowIDs.contains(windowID)
      case .retainAnimatedWindows(let windowIDs): !windowIDs.contains(windowID)
      default: false
      }
    }
  }

  @Test("reconcile: excludes ineligible windows from disabled Space geometry")
  func reconcileExcludesIneligibleWindowsFromDisabledSpaceGeometry() {
    var s = TilingScenario(
      [window(id: 1), window(id: 2), window(id: 3)],
      memberships: [1: [10], 2: [10, 11], 3: []]
    )
    s.reconcileAndReflow()

    #expect(s.plan(10) == nil)
    s.setLayout(.master, for: 10)
    #expect(s.plan(10) == [1: Self.full])
  }

  @Test("reconcile: cancels animation only for changed membership")
  func reconcileCancelsAnimationOnlyForChangedMembership() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()

    s.reconcile()
    #expect(!Self.stopsAnimating(1, s.effects))
    #expect(!Self.stopsAnimating(2, s.effects))

    s.memberships = [1: [11], 2: [10]]
    s.reconcile()
    #expect(Self.stopsAnimating(1, s.effects))
    #expect(!Self.stopsAnimating(2, s.effects))
  }

  @Test("reconcile: preserves floating window animation")
  func reconcilePreservesFloatingWindowAnimation() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setWindowLayout(.float, for: 1)

    s.reconcile()

    #expect(!Self.stopsAnimating(1, s.effects))
  }

  @Test("reconcile: cancels animation for transiently omitted windows")
  func reconcileCancelsAnimationForTransientlyOmittedWindows() {
    var s = TilingScenario([window(id: 1)])
    s.reconcileAndReflow()

    s.windows = [window(id: 1, displayID: nil)]
    s.reconcile()

    #expect(Self.stopsAnimating(1, s.effects))
  }

  @Test("reconcile: suspends the topology while it is unavailable")
  func reconcileSuspendsTheTopologyWhileItIsUnavailable() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    let layouts = s.model.layouts

    s.update { $0.suspendTopology(effects: &$1) }

    #expect(s.effects == [.cancelAllAnimations])
    #expect(s.model.topology == nil)
    #expect(s.model.dwindleAttempts.isEmpty)
    #expect(s.model.layouts == layouts)
  }

  @Test("reconcile: preserves surviving order and enablement across migration")
  func reconcilePreservesSurvivingOrderAndEnablementAcrossMigration() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    s.model.windowDidFocus(1)

    s.windows.append(window(id: 3))
    s.memberships = [1: [10], 2: [11], 3: [10]]
    s.reconcile()

    #expect(s.plan(10) == [1: Self.left, 3: Self.right])
    #expect(s.plan(11) == nil)
  }

  @Test("reconcile: preserves order and settings across batched removals")
  func reconcilePreservesOrderAndSettingsAcrossBatchedRemovals() {
    var s = TilingScenario((1...6).map { window(id: CGWindowID($0)) })
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    s.update { $0.changeMasterRatio(.absolute(0.65), for: 10, effects: &$1) }
    s.update { $0.swapWindowWithMaster(4, effects: &$1) }
    s.model.windowDidFocus(3)

    s.windows = [
      window(id: 1, isMinimized: true), window(id: 3), window(id: 4), window(id: 7), window(id: 8),
    ]
    s.reconcile()
    #expect(
      s.plan(10) == [
        4: CGRect(x: 0, y: 0, width: 650, height: 800),
        3: CGRect(x: 650, y: 0, width: 350, height: 267),
        7: CGRect(x: 650, y: 267, width: 350, height: 266),
        8: CGRect(x: 650, y: 533, width: 350, height: 267),
      ]
    )

    s.windows[0] = window(id: 1)
    s.reconcile()
    #expect(
      [4, 3, 7, 8, 1].map { s.model.cycledWindowID(from: $0, in: .next) } == [3, 7, 8, 1, 4]
    )

    s.windows = [window(id: 9)]
    s.reconcile()
    #expect(s.plan(10) == [9: Self.full])
  }

  @Test("reconcile: a new window splits the focused leaf")
  func reconcileANewWindowSplitsTheFocusedLeaf() {
    var s = TilingScenario([window(id: 1), window(id: 2), window(id: 3)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    s.model.windowDidFocus(1)

    s.windows.append(window(id: 4))
    s.reconcile()

    #expect(
      s.plan(10) == [
        1: CGRect(x: 0, y: 0, width: 500, height: 400),
        4: CGRect(x: 0, y: 400, width: 500, height: 400),
        2: CGRect(x: 500, y: 0, width: 500, height: 400),
        3: CGRect(x: 500, y: 400, width: 500, height: 400),
      ]
    )
  }

  @Test("reconcile: preserves minimized leaves but omits them from geometry")
  func reconcilePreservesMinimizedLeavesButOmitsThemFromGeometry() {
    var s = TilingScenario([window(id: 1), window(id: 2, isMinimized: true)])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    #expect(s.plan(10) == [1: Self.full])

    s.windows[1] = window(id: 2)
    s.reconcile()

    #expect(s.plan(10) == [1: Self.left, 2: Self.right])
  }

  @Test("reconcile: preserves native-fullscreen leaves at their prior position")
  func reconcilePreservesNativeFullscreenLeavesAtTheirPriorPosition() {
    var s = TilingScenario([window(id: 1), window(id: 2), window(id: 3)])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    s.model.windowDidFocus(3)
    let initialPlan = s.plan(10)

    s.memberships = [1: [12], 2: [10], 3: [10]]
    s.reconcile()
    s.memberships = nil
    s.reconcile()

    #expect(s.plan(10) == initialPlan)
  }

  @Test("reconcile: preserves state while display ownership is unresolved")
  func reconcilePreservesStateWhileDisplayOwnershipIsUnresolved() {
    var s = TilingScenario([window(id: 1), window(id: 2), window(id: 3)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    let initialPlan = s.plan(10)

    s.spaceDisplayID = "stale-display"
    s.reconcile()
    s.spaceDisplayID = "display"
    s.reconcile()

    #expect(s.plan(10) == initialPlan)
  }

  @Test("reconcile: tiles and migrates windows independently per monitor")
  func reconcileTilesAndMigratesWindowsIndependentlyPerMonitor() {
    var s = TilingScenario.sharedSpaces([
      window(id: 1, displayID: "display-a"),
      window(id: 2, displayID: "display-a"),
      window(id: 3, displayID: "display-b"),
    ])
    s.reconcileAndReflow()

    s.setLayout(.master, for: 10)
    #expect(s.plan(10, display: "display-a") == [1: Self.left, 2: Self.right])
    #expect(
      s.plan(10, display: "display-b") == [3: CGRect(x: 1_000, y: 0, width: 800, height: 800)])

    s.windows[1] = window(id: 2, displayID: "display-b")
    s.reconcile()

    #expect(s.plan(10, display: "display-a") == [1: Self.full])
    #expect(
      s.plan(10, display: "display-b") == [
        3: CGRect(x: 1_000, y: 0, width: 400, height: 800),
        2: CGRect(x: 1_400, y: 0, width: 400, height: 800),
      ]
    )
  }

  @Test("reconcile: a new monitor inherits the layout selection")
  func reconcileANewMonitorInheritsTheLayoutSelection() {
    var s = TilingScenario.sharedSpaces([])
    s.displays.removeValue(forKey: "display-b")
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)

    s.displays["display-b"] = CGRect(x: 1_000, y: 0, width: 800, height: 800)
    s.reconcile()

    #expect(s.plan(10, display: "display-b") == [:])
  }

  @Test("reconcile: new Spaces start from the layout settings for all Spaces")
  func reconcileNewSpacesStartFromTheLayoutSettingsForAllSpaces() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.normalSpaceIDs = [10]
    s.reconcileAndReflow()

    s.update {
      $0.setLayoutForSpaces(.master, effects: &$1)
      $0.changeMasterRatioForAllSpaces(.absolute(0.65), effects: &$1)
      $0.setMasterPlacementForAllSpaces(.bottom, effects: &$1)
      $0.setSplitDirectionPreservationForAllSpaces(true, effects: &$1)
    }
    let expectedPlan: [CGWindowID: CGRect] = [
      1: CGRect(x: 0, y: 280, width: 1_000, height: 520),
      2: CGRect(x: 0, y: 0, width: 1_000, height: 280),
    ]
    #expect(s.plan(10) == expectedPlan)

    s.normalSpaceIDs = [10, 11]
    s.visibleSpaceID = 11
    s.memberships = [1: [11], 2: [11]]
    s.reconcile()
    #expect(s.plan(11) == expectedPlan)

    s.setLayout(.dwindle, for: 11)
    s.displays["display"] = CGRect(x: 0, y: 0, width: 600, height: 1_000)
    s.reconcile()
    #expect(
      s.plan(11) == [
        1: CGRect(x: 0, y: 0, width: 300, height: 1_000),
        2: CGRect(x: 300, y: 0, width: 300, height: 1_000),
      ]
    )
  }

  @Test("reconcile: floats dialog-like windows unless a rule manages them")
  func reconcileFloatsDialogLikeWindowsUnlessARuleManagesThem() throws {
    var settings = window(id: 2)
    settings.isDialog = true
    settings.title = "Settings"
    var s = TilingScenario([window(id: 1), settings])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    #expect(s.plan(10) == [1: Self.full])
    #expect(s.model.tilingStatus(for: 2) == .floating(.dialog))

    try s.addRule(["title=^Settings$", "manage=on"])

    #expect(s.plan(10)?.keys.sorted() == [1, 2])
    #expect(s.model.tilingStatus(for: 2) == .tiled)
  }

  @Test("tilingStatus: explains why each window is or is not tiled")
  func tilingStatusExplainsWhyEachWindowIsOrIsNotTiled() throws {
    var ruled = window(id: 3)
    ruled.title = "Ruled"
    var s = TilingScenario(
      [
        window(id: 1), window(id: 2), ruled, window(id: 4, isMinimized: true),
        window(id: 5, isResizable: false), window(id: 6), window(id: 7),
      ],
      memberships: [1: [10], 2: [10], 3: [10], 4: [10], 5: [10], 6: [10, 11], 7: [11]]
    )
    try s.addRule(["title=^Ruled$", "manage=off"])
    s.setLayout(.dwindle, for: 10)
    s.setWindowLayout(.float, for: 2)

    #expect(s.model.tilingStatus(for: 1) == .tiled)
    #expect(s.model.tilingStatus(for: 2) == .floating(.manual))
    #expect(s.model.tilingStatus(for: 3) == .floating(.rule))
    #expect(s.model.tilingStatus(for: 4) == .excluded(.minimized))
    #expect(s.model.tilingStatus(for: 5) == .floating(.notResizable))
    #expect(s.model.tilingStatus(for: 6) == .floating(.multipleSpaces))
    #expect(s.model.tilingStatus(for: 7) == .floating(.floatLayout))
    #expect(s.model.tilingStatus(for: 99) == nil)
  }

  @Test(
    "rules: resolve precedence and restore layout defaults",
    arguments: [LayoutSelection.master, .monocle, .dwindle]
  )
  func rulesResolvePrecedenceAndRestoreLayoutDefaults(layout: LayoutSelection) throws {
    var finder = window(id: 2)
    finder.app = "Finder"
    var s = TilingScenario([window(id: 1), finder])
    s.reconcileAndReflow()
    s.setLayout(layout, for: 10)
    let initial = s.plan(10)

    try s.addRule(["label=finder", "app=^Finder$", "manage=off"])
    #expect(s.plan(10) == [1: Self.full])
    #expect(s.model.cycledWindowID(from: 1, in: .next) == nil)
    try s.addRule(["label=exception", "app=^Finder$", "manage=on"])
    #expect(s.plan(10) == initial)
    s.removeRule(labeled: "exception")
    #expect(s.plan(10) != initial)
    s.removeRule(labeled: "finder")
    #expect(s.plan(10) == initial)
  }

  @Test("isWindowTiled: only windows placed by an automatic layout are tiled")
  func isWindowTiledOnlyWindowsPlacedByAnAutomaticLayoutAreTiled() {
    var s = TilingScenario([window(id: 1, isMinimized: true), window(id: 2), window(id: 3)])
    s.reconcileAndReflow()
    #expect(!s.model.isWindowTiled(2))

    s.setLayout(.master, for: 10)
    #expect(s.model.isWindowTiled(2))
    #expect(!s.model.isWindowTiled(1))
    #expect(!s.model.isWindowTiled(99))

    s.setWindowLayout(.float, for: 2)
    #expect(!s.model.isWindowTiled(2))
    #expect(s.model.isWindowTiled(3))
  }

  @Test("setWindowLayout: retains manual overrides through rule edits until window closure")
  func setWindowLayoutRetainsManualOverridesThroughRuleEditsUntilWindowClosure() throws {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    let initial = s.plan(10)

    try s.addRule(["label=all", "manage=off"])
    s.setWindowLayout(.toggle, for: 1)
    s.setWindowLayout(.tile, for: 2)
    s.reconcile()
    #expect(s.plan(10) == initial)

    s.setWindowLayout(.float, for: 2)
    s.removeRule(labeled: "all")
    #expect(s.plan(10) == [1: Self.full])

    s.windows.removeLast()
    s.reconcile()
    s.windows.append(window(id: 2))
    s.reconcile()
    #expect(s.plan(10) == initial)
  }

  @Test("setWindowLayout: float removes a window and tile restores it")
  func setWindowLayoutFloatRemovesAWindowAndTileRestoresIt() {
    var s = TilingScenario([window(id: 1), window(id: 2), window(id: 3)])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    let initialPlan = s.plan(10)

    s.setWindowLayout(.float, for: 2)
    #expect(s.effects.first == .cancelAnimations([2]))
    #expect(s.plan(10) == [1: Self.left, 3: Self.right])

    s.setWindowLayout(.tile, for: 2)
    #expect(s.plan(10) == initialPlan)
  }

  @Test(
    "setWindowLayout: tiles a floating window on the display it moved to",
    arguments: [false, true]
  )
  func setWindowLayoutTilesAFloatingWindowOnTheDisplayItMovedTo(ruleFloated: Bool) throws {
    var moved = window(id: 1, displayID: "display-a")
    moved.title = "Moved"
    var s = TilingScenario.sharedSpaces([moved, window(id: 2, displayID: "display-b")])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    if ruleFloated {
      try s.addRule(["title=^Moved$", "manage=off"])
    } else {
      s.setWindowLayout(.float, for: 1)
    }

    moved = window(id: 1, displayID: "display-b")
    moved.title = "Moved"
    s.windows[0] = moved
    s.setWindowLayout(.tile, for: 1)

    #expect(s.plan(10, display: "display-a") == [:])
    #expect(
      s.plan(10, display: "display-b") == [
        2: CGRect(x: 1_000, y: 0, width: 400, height: 800),
        1: CGRect(x: 1_400, y: 0, width: 400, height: 800),
      ]
    )
  }

  @Test("setWindowLayout: toggle alternates floating participation")
  func setWindowLayoutToggleAlternatesFloatingParticipation() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setLayout(.master, for: 10)
    let tiledPlan = s.plan(10)

    s.setWindowLayout(.toggle, for: 2)
    #expect(s.plan(10) == [1: Self.full])

    s.setWindowLayout(.toggle, for: 2)
    #expect(s.plan(10) == tiledPlan)
  }

  @Test("setWindowLayout: floating the insertion anchor excludes it from focused insertion")
  func setWindowLayoutFloatingTheInsertionAnchorExcludesItFromFocusedInsertion() {
    var s = TilingScenario([window(id: 1), window(id: 2), window(id: 3)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    s.model.windowDidFocus(1)

    s.setWindowLayout(.float, for: 1)
    s.windows.append(window(id: 4))
    s.reconcile()

    #expect(
      s.plan(10) == [
        2: Self.left,
        3: CGRect(x: 500, y: 0, width: 500, height: 400),
        4: CGRect(x: 500, y: 400, width: 500, height: 400),
      ]
    )
  }

  @Test("cycledWindowID: includes fixed-size windows only in floating layouts")
  func cycledWindowIDIncludesFixedSizeWindowsOnlyInFloatingLayouts() {
    var s = TilingScenario(
      [
        window(id: 1), window(id: 2, isResizable: false),
        window(id: 3, isMinimized: true, isResizable: false),
        window(id: 4, isResizable: false),
      ],
      memberships: [1: [10], 2: [10], 3: [10], 4: [20]]
    )
    s.reconcileAndReflow()

    #expect(s.model.cycledWindowID(from: 1, in: .next) == 2)
    #expect(s.model.cycledWindowID(from: 2, in: .next) == 1)
    #expect(s.model.cycledWindowID(from: 1, in: .prev) == 2)
    #expect(s.model.cycledWindowID(from: 2, in: .prev) == 1)

    s.setLayout(.master, for: 10)
    #expect(s.model.cycledWindowID(from: 1, in: .next) == nil)
    #expect(s.model.cycledWindowID(from: 2, in: .next) == nil)
    #expect(s.plan(10) == [1: Self.full])

    s.setLayout(.float, for: 10)
    #expect(s.model.cycledWindowID(from: 1, in: .next) == 2)
    s.windows.removeAll { $0.id == 1 }
    s.reconcile()
    #expect(s.model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 10) == 2)
    #expect(s.model.cycledWindowID(from: 2, in: .next) == nil)
    s.windows.removeAll { $0.id == 2 }
    s.reconcile()
    #expect(s.model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 10) == nil)
  }

  @Test("cycledWindowID: resumes on the active Space after the focused window closes")
  func cycledWindowIDResumesOnTheActiveSpaceAfterTheFocusedWindowCloses() {
    var s = TilingScenario([
      window(id: 1), window(id: 2), window(id: 3), window(id: 4, isMinimized: true),
    ])
    s.reconcileAndReflow()
    s.model.windowDidFocus(1)
    s.windows.removeAll { $0.id == 1 }
    s.reconcile()

    #expect(s.model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 10) == 2)
    #expect(s.model.cycledWindowID(from: nil, in: .prev, fallbackSpaceID: 10) == 3)
    #expect(s.model.cycledWindowID(from: 1, in: .next, fallbackSpaceID: 10) == 2)
    #expect(s.model.cycledWindowID(from: 2, in: .next) == 3)
    #expect(s.model.cycledWindowID(from: 3, in: .next) == 2)

    s.windows.removeAll { $0.id == 3 }
    s.reconcile()
    #expect(s.model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 10) == 2)
    #expect(s.model.cycledWindowID(from: 2, in: .next) == nil)

    s.windows.removeAll { $0.id == 2 }
    s.reconcile()
    #expect(s.model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 10) == nil)
  }

  @Test(
    "layoutPlan: preserved split directions follow bounds without hidden windows",
    arguments: ["minimized", "floated"]
  )
  func layoutPlanPreservedSplitDirectionsFollowBoundsWithoutHiddenWindows(hiddenBy: String) {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    s.update { $0.setSplitDirectionPreservation(true, for: 10, effects: &$1) }
    _ = s.model.layoutPlan(for: layoutID(10))

    if hiddenBy == "minimized" {
      s.windows[0] = window(id: 1, isMinimized: true)
      s.reconcile()
    } else {
      s.setWindowLayout(.float, for: 1)
    }
    s.model.windowDidFocus(2)
    s.windows.append(window(id: 3))
    s.reconcile()

    #expect(s.plan(10) == [2: Self.left, 3: Self.right])
  }

  @Test(
    "windowDidFocus: retains pending focus unless a newer focus event supersedes it",
    arguments: [false, true]
  )
  func windowDidFocusRetainsPendingFocusUnlessANewerFocusEventSupersedesIt(focusChanged: Bool) {
    var s = TilingScenario([window(id: 1)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    s.model.windowDidFocus(1)

    s.windows.append(window(id: 2))
    s.memberships = [1: [10]]
    s.reconcile()
    s.model.windowDidFocus(2)
    s.reconcile()
    if focusChanged {
      s.model.windowDidFocus(1)
    }

    s.memberships = nil
    s.reconcile()
    s.windows.append(window(id: 3))
    s.reconcile()

    #expect(
      s.plan(10)
        == (focusChanged
          ? [
            1: CGRect(x: 0, y: 0, width: 500, height: 400),
            3: CGRect(x: 0, y: 400, width: 500, height: 400),
            2: Self.right,
          ]
          : [
            1: Self.left,
            2: CGRect(x: 500, y: 0, width: 500, height: 400),
            3: CGRect(x: 500, y: 400, width: 500, height: 400),
          ])
    )
  }

  @Test("windowFrameDidChange: retiles tiled windows and forgets a verified dwindle attempt")
  func windowFrameDidChangeRetilesTiledWindowsAndForgetsAVerifiedDwindleAttempt() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    s.reconcileAndReflow()
    s.setLayout(.dwindle, for: 10)
    s.update {
      $0.dwindleFramesDelivered(
        layoutID(10), attempt: 0, results: [1: true, 2: true], effects: &$1)
    }
    s.setWindowLayout(.float, for: 2)
    let attempts = s.model.dwindleAttempts

    s.update { $0.windowFrameDidChange(2, effects: &$1) }
    #expect(s.effects.isEmpty)
    #expect(s.model.dwindleAttempts == attempts)

    s.update {
      $0.dwindleFramesDelivered(
        layoutID(10),
        attempt: attempts[layoutID(10)]!.number,
        results: [1: true],
        effects: &$1
      )
    }
    s.update { $0.windowFrameDidChange(1, effects: &$1) }
    #expect(s.effects == [.schedule(.reconcile, after: .zero)])
    #expect(s.model.dwindleAttempts.isEmpty)
  }

  @Test("membershipChanges: reports windows whose Spaces changed")
  func membershipChangesReportsWindowsWhoseSpacesChanged() {
    var s = TilingScenario([window(id: 1), window(id: 2)])
    #expect(s.model.membershipChanges([1: [10]]) == [1])

    s.reconcile()
    #expect(s.model.membershipChanges([1: [10], 2: [10]]) == nil)
    #expect(s.model.membershipChanges([1: [11], 2: [10], 3: [10]]) == [1, 3])
    #expect(s.model.membershipChanges([1: [10]]) == [2])
  }

  @Test("dueFactRetryWindowIDs: backs off retries until the facts recover")
  func dueFactRetryWindowIDsBacksOffRetriesUntilTheFactsRecover() {
    var unavailable = window(id: 1)
    unavailable.hasUnavailableFacts = true
    var s = TilingScenario([unavailable, window(id: 2)])
    s.reconcile()

    let due = (1...8).map { _ in !s.model.dueFactRetryWindowIDs().isEmpty }
    #expect(due == [true, false, true, false, false, false, true, false])

    s.windows[0] = window(id: 1)
    s.reconcile()
    #expect(s.model.dueFactRetryWindowIDs().isEmpty)
    #expect(s.model.factRetry == FactRetryState())
  }
}
