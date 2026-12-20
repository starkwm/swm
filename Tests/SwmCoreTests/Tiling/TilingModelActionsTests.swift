import CoreGraphics
import Testing

@testable import SwmCore

@Suite("TilingModel actions")
struct TilingModelActionsTests {
  private static let left = CGRect(x: 0, y: 0, width: 500, height: 800)
  private static let right = CGRect(x: 500, y: 0, width: 500, height: 800)
  private static let topRight = CGRect(x: 500, y: 0, width: 500, height: 400)
  private static let bottomRight = CGRect(x: 500, y: 400, width: 500, height: 400)

  @Test(
    "swapWindow: exchanges neighbouring windows and focuses the moved one",
    arguments: [LayoutSelection.master, .dwindle]
  )
  func swapWindowExchangesNeighbouringWindowsAndFocusesTheMovedOne(selection: LayoutSelection) {
    var model = TilingModel.tiling([1, 2, 3], selection: selection)

    var swapped = [Bool]()
    _ = model.effects {
      swapped.append($0.swapWindow(2, in: .down, floatingFrames: [:], effects: &$1))
      swapped.append($0.swapWindow(2, in: .down, floatingFrames: [:], effects: &$1))
      swapped.append($0.swapWindow(99, in: .left, floatingFrames: [:], effects: &$1))
    }

    #expect(swapped == [true, false, false])
    #expect(
      model.layoutPlan(for: layoutID(10)) == [1: Self.left, 3: Self.topRight, 2: Self.bottomRight])
    #expect(model.layouts[layoutID(10)]?.focusedWindowID == 2)
  }

  @Test("swapWindow: trades current frames with a floating neighbour")
  func swapWindowTradesCurrentFramesWithAFloatingNeighbour() {
    var model = TilingModel.tiling([1, 2])
    let frames: [CGWindowID: CGRect] = [1: Self.left, 2: Self.right]

    var swapped = false
    let effects = model.effects {
      swapped = $0.swapWindow(1, in: .right, floatingFrames: frames, effects: &$1)
    }

    #expect(model.floatingSwapCandidates(for: 1) == [1, 2])
    #expect(swapped)
    #expect(effects == [.applyFrames([1: Self.right, 2: Self.left])])
    #expect(TilingModel.tiling([1, 2], selection: .master).floatingSwapCandidates(for: 1) == nil)
    #expect(
      TilingModel.tiling([1, 2], spaceIDs: [10, 11], visibleSpaceID: 11)
        .floatingSwapCandidates(for: 1) == nil
    )
  }

  @Test("swapWindowWithMaster: skips floated leaves")
  func swapWindowWithMasterSkipsFloatedLeaves() {
    var model = TilingModel.tiling([1, 2, 3, 4], selection: .master)
    model.windows[1]?.floatingOverride = true

    #expect(model.masterWindowID(inLayoutContaining: 3) == 2)
    var swapped = [Bool]()
    _ = model.effects {
      swapped.append($0.swapWindowWithMaster(3, effects: &$1))
      swapped.append($0.swapWindowWithMaster(1, effects: &$1))
      swapped.append($0.swapWindowWithMaster(99, effects: &$1))
    }

    #expect(swapped == [true, false, false])
    #expect(model.masterWindowID(inLayoutContaining: 3) == 3)
    #expect(
      model.layoutPlan(for: layoutID(10)) == [3: Self.left, 2: Self.topRight, 4: Self.bottomRight]
    )
  }

  @Test("masterWindowID: find the first available master window")
  func masterWindowIDFindTheFirstAvailableMasterWindow() {
    var model = TilingModel.tiling([1, 2, 3], selection: .master)
    model.layouts[layoutID(10)]?.omittedWindowIDs = [1]

    #expect(model.masterWindowID(inLayoutContaining: 3) == 2)
    model.windows[2]?.floatingOverride = true
    #expect(model.masterWindowID(inLayoutContaining: 3) == 3)
    model.layouts[layoutID(10)]?.selection = .dwindle
    #expect(model.masterWindowID(inLayoutContaining: 3) == nil)
  }

  @Test(
    "setWindowLayout: records the user's choice for reconcile to apply",
    arguments: [
      (WindowLayoutSelection.float, false, true),
      (.tile, true, false),
      (.toggle, false, true),
      (.toggle, true, false),
    ]
  )
  func setWindowLayoutRecordsTheUsersChoiceForReconcileToApply(
    selection: WindowLayoutSelection,
    floating: Bool,
    expected: Bool
  ) {
    var model = TilingModel.tiling([1, 2], selection: .master)
    model.windows[2]?.floatingOverride = floating
    model.layouts[layoutID(10)]?.focusedWindowID = 2

    var layout: TilingLayoutID?
    let effects = model.effects { layout = $0.setWindowLayout(selection, for: 2, effects: &$1) }

    #expect(layout == layoutID(10))
    #expect(effects == [.cancelAnimations([2])])
    #expect(model.windows[2]?.manualFloating == expected)
    #expect(model.layouts[layoutID(10)]?.focusedWindowID == (expected ? nil : 2))
  }

  @Test("setWindowLayout: ignores windows outside exactly one layout")
  func setWindowLayoutIgnoresWindowsOutsideExactlyOneLayout() {
    var model = TilingModel.tiling([1, 2], selection: .master, spaceIDs: [10, 11])
    model.topology = model.topology.map {
      SpaceTopology(
        spacesByID: $0.spacesByID,
        visibleSpaceIDByDisplayID: $0.visibleSpaceIDByDisplayID,
        spaceIDsByWindowID: [1: [10], 2: [10, 11]],
        displaysByID: $0.displaysByID
      )
    }
    let before = model

    var layouts = [TilingLayoutID?]()
    let effects = model.effects {
      layouts.append($0.setWindowLayout(.float, for: 2, effects: &$1))
      layouts.append($0.setWindowLayout(.float, for: 99, effects: &$1))
    }

    #expect(layouts == [nil, nil])
    #expect(effects.isEmpty)
    #expect(model == before)
  }

  @Test("cycledWindowID: follows layout order, wraps, and skips unavailable windows")
  func cycledWindowIDFollowsLayoutOrderWrapsAndSkipsUnavailableWindows() {
    var model = TilingModel.tiling([1, 2, 3], selection: .dwindle)
    model.layouts[layoutID(10)]?.omittedWindowIDs = [3]

    #expect(model.cycledWindowID(from: 1, in: .next) == 2)
    #expect(model.cycledWindowID(from: 2, in: .next) == 1)
    #expect(model.cycledWindowID(from: 1, in: .prev) == 2)
    #expect(model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 10) == 1)
    #expect(model.cycledWindowID(from: nil, in: .prev, fallbackSpaceID: 10) == 2)
    #expect(model.cycledWindowID(from: nil, in: .next, fallbackSpaceID: 99) == nil)

    model.windows[2]?.floatingOverride = true
    #expect(model.cycledWindowID(from: 1, in: .next) == nil)
  }

  @Test("swapWindowInOrder: exchanges adjacent leaves and wraps")
  func swapWindowInOrderExchangesAdjacentLeavesAndWraps() {
    var model = TilingModel.tiling([1, 2, 3], selection: .master)

    var swapped = [Bool]()
    _ = model.effects { swapped.append($0.swapWindowInOrder(1, in: .prev, effects: &$1)) }
    #expect(
      model.layoutPlan(for: layoutID(10)) == [3: Self.left, 2: Self.topRight, 1: Self.bottomRight]
    )

    model.layouts[layoutID(10)]?.selection = .float
    _ = model.effects { swapped.append($0.swapWindowInOrder(1, in: .next, effects: &$1)) }
    #expect(swapped == [true, false])
  }

  @Test("changeDwindleSplitRatio: adjust a window's nearest split")
  func changeDwindleSplitRatioAdjustAWindowsNearestSplit() {
    var model = TilingModel.tiling([1, 2, 3], selection: .dwindle)

    var ratios = [CGFloat?]()
    let effects = model.effects {
      ratios.append($0.changeDwindleSplitRatio(.relative(0.2), for: 1, effects: &$1))
      ratios.append($0.changeDwindleSplitRatio(.absolute(0.4), for: 99, effects: &$1))
    }

    let frames: [CGWindowID: CGRect] = [
      1: CGRect(x: 0, y: 0, width: 700, height: 800),
      2: CGRect(x: 700, y: 0, width: 300, height: 400),
      3: CGRect(x: 700, y: 400, width: 300, height: 400),
    ]
    #expect(ratios == [0.7, nil])
    #expect(
      effects == [
        .cancelAnimations([1, 2, 3]), .applyDwindleFrames(layoutID(10), attempt: 0, frames),
      ]
    )
    #expect(model.layoutPlan(for: layoutID(10)) == frames)
  }

  @Test("toggleDwindleSplit: toggle the nearest preserved split")
  func toggleDwindleSplitToggleTheNearestPreservedSplit() {
    var model = TilingModel.tiling([1, 2, 3], selection: .dwindle)
    let before = model

    var toggled = [Bool]()
    _ = model.effects { toggled.append($0.toggleDwindleSplit(for: 2, effects: &$1)) }
    #expect(model == before)

    model.layouts[layoutID(10)]?.preserveSplitDirections = true
    _ = model.effects { toggled.append($0.toggleDwindleSplit(for: 2, effects: &$1)) }
    #expect(
      model.layoutPlan(for: layoutID(10)) == [
        1: Self.left,
        2: CGRect(x: 500, y: 0, width: 250, height: 800),
        3: CGRect(x: 750, y: 0, width: 250, height: 800),
      ]
    )

    _ = model.effects { toggled.append($0.toggleDwindleSplit(for: 2, effects: &$1)) }
    #expect(
      model.layoutPlan(for: layoutID(10)) == [1: Self.left, 2: Self.topRight, 3: Self.bottomRight]
    )
    #expect(toggled == [false, true, true])
  }

  @Test("swapDwindleSplit: swap the nearest sibling subtrees")
  func swapDwindleSplitSwapTheNearestSiblingSubtrees() {
    var model = TilingModel.tiling([1, 2, 3], selection: .dwindle)

    var swapped = false
    _ = model.effects { swapped = $0.swapDwindleSplit(for: 2, effects: &$1) }

    #expect(swapped)
    #expect(
      model.layoutPlan(for: layoutID(10)) == [1: Self.left, 3: Self.topRight, 2: Self.bottomRight]
    )
  }

  @Test(
    "dwindle split commands: target the visible split when a sibling is hidden",
    arguments: [false, true]
  )
  func dwindleSplitCommandsTargetTheVisibleSplitWhenASiblingIsHidden(floated: Bool) {
    var model = TilingModel.tiling([1, 2, 3], selection: .dwindle)
    if floated {
      model.windows[3]?.floatingOverride = true
    } else {
      model.layouts[layoutID(10)]?.omittedWindowIDs = [3]
    }
    let narrow = CGRect(x: 800, y: 0, width: 200, height: 800)
    let wide = CGRect(x: 0, y: 0, width: 800, height: 800)

    var ratio: CGFloat?
    _ = model.effects { ratio = $0.changeDwindleSplitRatio(.absolute(0.2), for: 2, effects: &$1) }
    #expect(ratio == 0.2)
    #expect(model.layoutPlan(for: layoutID(10)) == [1: wide, 2: narrow])

    var swapped = false
    _ = model.effects { swapped = $0.swapDwindleSplit(for: 2, effects: &$1) }
    #expect(swapped)
    #expect(model.layoutPlan(for: layoutID(10)) == [2: wide, 1: narrow])
  }
}
