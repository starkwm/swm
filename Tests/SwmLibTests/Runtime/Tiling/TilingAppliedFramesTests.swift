import CoreGraphics
import SwmCore
import Testing

@testable import SwmLib

/// Checks the frames that tiling commands and lifecycle changes deliver to windows.
///
/// The other tiling tests mostly check computed layout plans. These run the real frame
/// reconciler against a fake app, so a change to how or when frames are sent shows up here.
@MainActor
@Suite("Tiling applied frames")
struct TilingAppliedFramesTests {
  @Test("commands deliver their layout's frames", arguments: FrameCommand.allCases)
  func commandsDeliverTheirLayoutsFrames(_ command: FrameCommand) async throws {
    let harness = FrameHarness(windows: [window(id: 1), finderWindow(id: 2), window(id: 3)])
    harness.tiling.initialize()
    harness.tiling.setLayout(command.initialLayout, for: 10)
    try command.prepare(harness.tiling)
    try await harness.settle()

    #expect(try command.run(harness.tiling))
    try await harness.settle()

    #expect(harness.frames(1, 2, 3) == command.expectedFrames)
  }

  @Test(
    "lifecycle: opening and closing windows retiles the rest",
    arguments: [LayoutSelection.master, .monocle, .dwindle]
  )
  func lifecycleOpeningAndClosingWindowsRetilesTheRest(layout: LayoutSelection) async throws {
    let harness = FrameHarness(windows: [window(id: 1), window(id: 2)])
    harness.tiling.initialize()
    harness.tiling.setLayout(layout, for: 10)
    try await harness.settle()

    harness.windows.append(window(id: 3))
    harness.tiling.reconcileAndReflowVisibleSpaces()
    try await harness.settle()
    #expect(harness.frames(1, 2, 3) == ThreeWindowFrames.of(layout))

    harness.windows.removeAll { $0.id == 2 }
    harness.tiling.reconcileAndReflowVisibleSpaces()
    try await harness.settle()
    let expected: [CGWindowID: CGRect] =
      switch layout {
      case .monocle: [1: fullScreen, 3: fullScreen]
      default: [1: leftHalf, 3: rightHalf]
      }
    #expect(harness.frames(1, 3) == expected)
  }

  @Test("lifecycle: a window moved to another Space leaves its layout")
  func lifecycleAWindowMovedToAnotherSpaceLeavesItsLayout() async throws {
    let harness = FrameHarness(windows: [window(id: 1), window(id: 2), window(id: 3)])
    harness.tiling.initialize()
    harness.tiling.setLayout(.master, for: 10)
    try await harness.settle()

    harness.memberships[2] = [11]
    harness.tiling.reconcileAndReflowVisibleSpaces()
    try await harness.settle()

    #expect(harness.frames(1, 3) == [1: leftHalf, 3: rightHalf])
  }

  @Test("lifecycle: removing a display retiles its windows on the remaining one")
  func lifecycleRemovingADisplayRetilesItsWindowsOnTheRemainingOne() async throws {
    let harness = FrameHarness(
      windows: [
        window(id: 1, displayID: "display-a"),
        window(id: 2, displayID: "display-a"),
        window(id: 3, displayID: "display-b"),
      ],
      displays: [
        "display-a": CGRect(x: 0, y: 0, width: 1_000, height: 800),
        "display-b": CGRect(x: 1_000, y: 0, width: 800, height: 800),
      ]
    )
    harness.tiling.initialize()
    harness.tiling.setLayout(.master, for: 10)
    try await harness.settle()
    #expect(
      harness.frames(1, 2, 3) == [
        1: leftHalf, 2: rightHalf, 3: CGRect(x: 1_000, y: 0, width: 800, height: 800),
      ]
    )

    harness.displays.removeValue(forKey: "display-b")
    harness.windows[2] = window(id: 3, displayID: "display-a")
    harness.tiling.reconcileAndReflowVisibleSpaces()
    try await harness.settle()

    #expect(harness.frames(1, 2, 3) == ThreeWindowFrames.master)
  }

  @Test("reload: restoring settings and rules retiles to the saved layout")
  func reloadRestoringSettingsAndRulesRetilesToTheSavedLayout() async throws {
    let harness = FrameHarness(windows: [window(id: 1), finderWindow(id: 2), window(id: 3)])
    harness.tiling.initialize()
    harness.tiling.setLayout(.master, for: 10)
    let saved = harness.tiling.settingsSnapshot()
    harness.tiling.setLayout(.monocle, for: 10)
    try harness.tiling.addRule(finderRule())
    try await harness.settle()

    harness.tiling.replaceRules([])
    #expect(harness.tiling.restoreSettings(saved))
    harness.tiling.reconcileAndReflowVisibleSpaces()
    try await harness.settle()

    #expect(harness.frames(1, 2, 3) == ThreeWindowFrames.master)
  }

  @Test("invariantViolations: reports state left behind for a closed window")
  func invariantViolationsReportsStateLeftBehindForAClosedWindow() {
    let harness = FrameHarness(windows: [window(id: 1), window(id: 2)])
    harness.tiling.initialize()
    harness.tiling.setLayout(.master, for: 10)
    #expect(harness.tiling.invariantViolations(liveWindowIDs: [1, 2]).isEmpty)

    #expect(
      harness.tiling.invariantViolations(liveWindowIDs: [1]) == [
        "layout \(layoutID(10)) holds closed window 2",
        "layoutIDByWindowID holds closed window 2",
        "dispositionByWindowID holds closed window 2",
        "ruleActionsByWindowID holds closed window 2",
      ]
    )
  }
}

/// One tiling command, as an IPC handler issues it, with the frames it must produce.
enum FrameCommand: String, CaseIterable, Sendable, CustomTestStringConvertible {
  case setMasterLayout = "config layout master"
  case setMonocleLayout = "config layout monocle"
  case setDwindleLayout = "config layout dwindle"
  case setLayoutForAllSpaces = "config layout master (global)"
  case changeMasterRatio = "config master-ratio --space"
  case changeMasterRatioForAllSpaces = "config master-ratio (global)"
  case setMasterPlacement = "config master-placement --space"
  case setMasterPlacementForAllSpaces = "config master-placement (global)"
  case cycleMasterPlacement = "config master-placement next"
  case changeSplitRatio = "config split-ratio --space"
  case changeSplitRatioForAllSpaces = "config split-ratio (global)"
  case setGap = "config gap --space"
  case setPaddingForAllSpaces = "config padding (global)"
  case swapWindow = "window swap down"
  case swapWindowWithMaster = "window swap master"
  case swapWindowInOrder = "window swap next"
  case floatWindow = "window float on"
  case tileWindow = "window float off"
  case toggleWindowLayout = "window float toggle"
  case changeDwindleSplitRatio = "window split-ratio"
  case toggleDwindleSplit = "window toggle-split"
  case swapDwindleSplit = "window swap-split"
  case addRule = "rule add manage=off"
  case removeRule = "rule remove"
  case removeAllRules = "rule clear"

  var testDescription: String { rawValue }

  var initialLayout: LayoutSelection {
    switch self {
    case .setMasterLayout, .setMonocleLayout, .setDwindleLayout, .setLayoutForAllSpaces: .float
    case .changeSplitRatio, .changeSplitRatioForAllSpaces, .changeDwindleSplitRatio,
      .toggleDwindleSplit, .swapDwindleSplit:
      .dwindle
    default: .master
    }
  }

  @MainActor func prepare(_ tiling: Tiling) throws {
    switch self {
    case .tileWindow: tiling.setWindowLayout(.float, for: 2)
    case .toggleDwindleSplit: _ = tiling.setSplitDirectionPreservation(true, for: 10)
    case .removeRule, .removeAllRules: try tiling.addRule(finderRule())
    default: break
    }
  }

  @MainActor func run(_ tiling: Tiling) throws -> Bool {
    switch self {
    case .setMasterLayout: return tiling.setLayout(.master, for: 10)
    case .setMonocleLayout: return tiling.setLayout(.monocle, for: 10)
    case .setDwindleLayout: return tiling.setLayout(.dwindle, for: 10)
    case .setLayoutForAllSpaces: tiling.setLayoutForSpaces(.master)
    case .changeMasterRatio: return tiling.changeMasterRatio(.absolute(0.6), for: 10)
    case .changeMasterRatioForAllSpaces: tiling.changeMasterRatioForAllSpaces(.absolute(0.6))
    case .setMasterPlacement: return tiling.setMasterPlacement(.right, for: 10)
    case .setMasterPlacementForAllSpaces: tiling.setMasterPlacementForAllSpaces(.right)
    case .cycleMasterPlacement: return tiling.cycleMasterPlacement(.next, for: 10) == .top
    case .changeSplitRatio: return tiling.changeSplitRatio(.absolute(0.7), for: 10)
    case .changeSplitRatioForAllSpaces: tiling.changeSplitRatioForAllSpaces(.absolute(0.7))
    case .setGap:
      tiling.spaces.setGap(10, for: 10)
      tiling.reflow(spaceID: 10)
    case .setPaddingForAllSpaces:
      tiling.spaces.updateAllSettings {
        $0.padding = SpacePadding(top: 20, bottom: 20, left: 20, right: 20)
      }
      tiling.reflowVisibleSpaces()
    case .swapWindow: return tiling.swapWindow(2, in: .down)
    case .swapWindowWithMaster: return tiling.swapWindowWithMaster(3)
    case .swapWindowInOrder: return tiling.swapWindowInOrder(1, in: .next)
    case .floatWindow: return tiling.setWindowLayout(.float, for: 2)
    case .tileWindow: return tiling.setWindowLayout(.tile, for: 2)
    case .toggleWindowLayout: return tiling.setWindowLayout(.toggle, for: 2)
    case .changeDwindleSplitRatio:
      return tiling.changeDwindleSplitRatio(.absolute(0.7), for: 1) != nil
    case .toggleDwindleSplit: return tiling.toggleDwindleSplit(for: 3)
    case .swapDwindleSplit: return tiling.swapDwindleSplit(for: 1)
    case .addRule: try tiling.addRule(finderRule())
    case .removeRule: try tiling.removeRule(selector: "finder")
    case .removeAllRules: tiling.removeAllRules()
    }
    return true
  }

  var expectedFrames: [CGWindowID: CGRect] {
    switch self {
    case .setMasterLayout, .setLayoutForAllSpaces, .tileWindow, .removeRule, .removeAllRules:
      ThreeWindowFrames.master
    case .setMonocleLayout:
      ThreeWindowFrames.monocle
    case .setDwindleLayout:
      ThreeWindowFrames.dwindle
    case .changeMasterRatio, .changeMasterRatioForAllSpaces:
      [
        1: CGRect(x: 0, y: 0, width: 600, height: 800),
        2: CGRect(x: 600, y: 0, width: 400, height: 400),
        3: CGRect(x: 600, y: 400, width: 400, height: 400),
      ]
    case .setMasterPlacement, .setMasterPlacementForAllSpaces:
      [
        1: CGRect(x: 500, y: 0, width: 500, height: 800),
        2: CGRect(x: 0, y: 0, width: 500, height: 400),
        3: CGRect(x: 0, y: 400, width: 500, height: 400),
      ]
    case .cycleMasterPlacement:
      [
        1: CGRect(x: 0, y: 0, width: 1_000, height: 400),
        2: CGRect(x: 0, y: 400, width: 500, height: 400),
        3: CGRect(x: 500, y: 400, width: 500, height: 400),
      ]
    case .changeSplitRatio, .changeSplitRatioForAllSpaces:
      [
        1: CGRect(x: 0, y: 0, width: 700, height: 800),
        2: CGRect(x: 700, y: 0, width: 300, height: 560),
        3: CGRect(x: 700, y: 560, width: 300, height: 240),
      ]
    case .setGap:
      [
        1: CGRect(x: 0, y: 0, width: 495, height: 800),
        2: CGRect(x: 505, y: 0, width: 495, height: 395),
        3: CGRect(x: 505, y: 405, width: 495, height: 395),
      ]
    case .setPaddingForAllSpaces:
      [
        1: CGRect(x: 20, y: 20, width: 480, height: 760),
        2: CGRect(x: 500, y: 20, width: 480, height: 380),
        3: CGRect(x: 500, y: 400, width: 480, height: 380),
      ]
    case .swapWindow:
      [1: leftHalf, 2: bottomRightQuarter, 3: topRightQuarter]
    case .swapWindowWithMaster:
      [3: leftHalf, 2: topRightQuarter, 1: bottomRightQuarter]
    case .swapWindowInOrder:
      [2: leftHalf, 1: topRightQuarter, 3: bottomRightQuarter]
    case .floatWindow, .toggleWindowLayout, .addRule:
      [1: leftHalf, 2: topRightQuarter, 3: rightHalf]
    case .changeDwindleSplitRatio:
      [
        1: CGRect(x: 0, y: 0, width: 700, height: 800),
        2: CGRect(x: 700, y: 0, width: 300, height: 400),
        3: CGRect(x: 700, y: 400, width: 300, height: 400),
      ]
    case .toggleDwindleSplit:
      [
        1: leftHalf,
        2: CGRect(x: 500, y: 0, width: 250, height: 800),
        3: CGRect(x: 750, y: 0, width: 250, height: 800),
      ]
    case .swapDwindleSplit:
      [
        2: CGRect(x: 0, y: 0, width: 500, height: 400),
        3: CGRect(x: 0, y: 400, width: 500, height: 400),
        1: rightHalf,
      ]
    }
  }
}

/// Frames for windows 1, 2 and 3 in each layout on the 1000 × 800 test display.
enum ThreeWindowFrames {
  static let master: [CGWindowID: CGRect] = [
    1: leftHalf, 2: topRightQuarter, 3: bottomRightQuarter,
  ]
  static let monocle: [CGWindowID: CGRect] = [1: fullScreen, 2: fullScreen, 3: fullScreen]
  static let dwindle: [CGWindowID: CGRect] = master

  static func of(_ layout: LayoutSelection) -> [CGWindowID: CGRect] {
    switch layout {
    case .master: master
    case .monocle: monocle
    case .dwindle: dwindle
    case .float: [:]
    }
  }
}

private let fullScreen = CGRect(x: 0, y: 0, width: 1_000, height: 800)
private let leftHalf = CGRect(x: 0, y: 0, width: 500, height: 800)
private let rightHalf = CGRect(x: 500, y: 0, width: 500, height: 800)
private let topRightQuarter = CGRect(x: 500, y: 0, width: 500, height: 400)
private let bottomRightQuarter = CGRect(x: 500, y: 400, width: 500, height: 400)

private func finderWindow(id: CGWindowID) -> TilingWindowSnapshot {
  var finder = window(id: id)
  finder.app = "Finder"
  return finder
}

private func finderRule() throws -> WindowRule {
  try WindowRule.parse(arguments: ["label=finder", "app=^Finder$", "manage=off"])
}

/// A tiling instance wired to the real frame reconciler and a fake app, over a topology
/// whose windows, Space memberships and displays a test can change between reconciles.
@MainActor
private final class FrameHarness {
  var windows: [TilingWindowSnapshot]
  var memberships: [CGWindowID: Set<UInt64>]
  var displays: [String: CGRect]
  let app = AnimationTestApp(processID: 1)
  private(set) var tiling: Tiling!
  private let reconciler: WindowFrameReconciler

  init(
    windows: [TilingWindowSnapshot],
    displays: [String: CGRect] = ["display": CGRect(x: 0, y: 0, width: 1_000, height: 800)]
  ) {
    self.windows = windows
    self.memberships = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, [10]) })
    self.displays = displays
    reconciler = makeTestReconciler(app, automaticallySchedule: true)
    tiling = Tiling(
      snapshot: { [unowned self] in
        TilingReconciliationSnapshot(windows: self.windows, topology: self.topology())
      },
      spaces: Spaces(activeSpaceID: nil),
      frameReconciler: reconciler,
      windowSpaceMembership: { [unowned self] in self.topology().spaceIDsByWindowID },
      ruleDisplayIDs: { [unowned self] in self.displays.keys.sorted() },
      ruleSpaceIDs: { [10, 11] }
    )
  }

  func settle() async throws {
    try await waitForAnimation { reconciler.isIdle }
    await tiling.waitForScheduledReconcile()
    try await waitForAnimation { reconciler.isIdle }
  }

  func frames(_ ids: CGWindowID...) -> [CGWindowID: CGRect] {
    Dictionary(uniqueKeysWithValues: ids.map { ($0, app.frame(for: $0)) })
  }

  private func topology() -> SpaceTopology {
    SpaceTopology(
      spacesByID: [
        10: SpaceTopologyDescriptor(id: 10, displayID: "Main", type: .normal),
        11: SpaceTopologyDescriptor(id: 11, displayID: "Main", type: .normal),
      ],
      visibleSpaceIDByDisplayID: ["Main": 10],
      spaceIDsByWindowID: Dictionary(
        uniqueKeysWithValues: windows.map { ($0.id, memberships[$0.id] ?? [10]) }
      ),
      displaysByID: displays.mapValues(SpaceTopologyDisplay.init(visibleFrame:))
    )
  }
}
