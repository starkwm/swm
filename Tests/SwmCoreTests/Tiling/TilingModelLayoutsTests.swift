import CoreGraphics
import Testing

@testable import SwmCore

@Suite("TilingModel layouts")
struct TilingModelLayoutsTests {
  private static let halves: [CGWindowID: CGRect] = [
    1: CGRect(x: 0, y: 0, width: 500, height: 800),
    2: CGRect(x: 500, y: 0, width: 500, height: 800),
  ]

  @Test(
    "setLayout: cancels animations, then reflows or reconciles",
    arguments: [
      (LayoutSelection.master, [TilingEffect.applyFrames(halves)]),
      (.monocle, [.applyFrames([1: displayFrame, 2: displayFrame])]),
      (.dwindle, [.applyDwindleFrames(layoutID(10), attempt: 0, halves)]),
      (.float, [.readSnapshot(ruleTargets: false)]),
    ]
  )
  func setLayoutCancelsAnimationsThenReflowsOrReconciles(
    selection: LayoutSelection,
    expected: [TilingEffect]
  ) {
    var model = TilingModel.tiling([1, 2], selection: .master)
    model.defaults.selection = .float

    var updated = false
    let effects = model.effects { updated = $0.setLayout(selection, for: 10, effects: &$1) }

    #expect(updated)
    #expect(effects == [.cancelAnimations([1, 2])] + expected)
    #expect(model.layouts[layoutID(10)]?.selection == selection)
    #expect(model.defaults.selection == .float)
  }

  @Test("setLayout: plans dwindle geometry and tracks the attempt")
  func setLayoutPlansDwindleGeometryAndTracksTheAttempt() {
    var model = TilingModel.tiling([1, 2, 3, 4])

    _ = model.effects { $0.setLayout(.dwindle, for: 10, effects: &$1) }

    #expect(
      model.layoutPlan(for: layoutID(10)) == [
        1: CGRect(x: 0, y: 0, width: 500, height: 800),
        2: CGRect(x: 500, y: 0, width: 500, height: 400),
        3: CGRect(x: 500, y: 400, width: 250, height: 400),
        4: CGRect(x: 750, y: 400, width: 250, height: 400),
      ]
    )
    #expect(model.dwindleAttempts[layoutID(10)]?.number == 0)
    #expect(model.dwindleAttempts[layoutID(10)]?.isPending == true)
    #expect(model.nextDwindleAttemptNumber == 1)
  }

  @Test("setLayout: ignores a Space with no layout")
  func setLayoutIgnoresASpaceWithNoLayout() {
    var model = TilingModel.tiling([1, 2])
    let before = model

    var updated = true
    let effects = model.effects { updated = $0.setLayout(.master, for: 99, effects: &$1) }

    #expect(!updated)
    #expect(effects.isEmpty)
    #expect(model == before)
  }

  @Test(
    "changeMasterRatio/setMasterPlacement: update ratio and placement for a Space",
    arguments: [
      (
        MasterPlacement.right,
        [
          CGWindowID(1): CGRect(x: 400, y: 0, width: 600, height: 800),
          2: CGRect(x: 0, y: 0, width: 400, height: 400),
          3: CGRect(x: 0, y: 400, width: 400, height: 400),
        ]
      ),
      (
        .top,
        [
          1: CGRect(x: 0, y: 0, width: 1000, height: 480),
          2: CGRect(x: 0, y: 480, width: 500, height: 320),
          3: CGRect(x: 500, y: 480, width: 500, height: 320),
        ]
      ),
      (
        .bottom,
        [
          1: CGRect(x: 0, y: 320, width: 1000, height: 480),
          2: CGRect(x: 0, y: 0, width: 500, height: 320),
          3: CGRect(x: 500, y: 0, width: 500, height: 320),
        ]
      ),
    ]
  )
  func changeMasterRatioSetMasterPlacementUpdateRatioAndPlacementForASpace(
    placement: MasterPlacement,
    frames: [CGWindowID: CGRect]
  ) {
    var model = TilingModel.tiling([1, 2, 3], selection: .master)

    var updated = (false, false)
    _ = model.effects { updated.0 = $0.changeMasterRatio(.absolute(0.6), for: 10, effects: &$1) }
    let effects = model.effects {
      updated.1 = $0.setMasterPlacement(placement, for: 10, effects: &$1)
    }

    #expect(updated == (true, true))
    #expect(effects == [.cancelAnimations([1, 2, 3]), .applyFrames(frames)])
    #expect(model.layoutPlan(for: layoutID(10)) == frames)
  }

  @Test("changeMasterRatio: reflows only master layouts")
  func changeMasterRatioReflowsOnlyMasterLayouts() {
    var model = TilingModel.tiling([1, 2], selection: .dwindle)

    let effects = model.effects { $0.changeMasterRatio(.absolute(0.6), for: 10, effects: &$1) }

    #expect(effects == [.cancelAnimations([1, 2])])
    #expect(model.layouts[layoutID(10)]?.masterRatio == 0.6)
  }

  @Test("cycleMasterPlacement: cycle placement clockwise and counter-clockwise")
  func cycleMasterPlacementCyclePlacementClockwiseAndCounterClockwise() {
    var model = TilingModel.tiling([1, 2], selection: .master)

    var placements = [MasterPlacement?]()
    _ = model.effects { placements.append($0.cycleMasterPlacement(.next, for: 10, effects: &$1)) }
    _ = model.effects { placements.append($0.cycleMasterPlacement(.prev, for: 10, effects: &$1)) }
    _ = model.effects { placements.append($0.cycleMasterPlacement(.next, for: 99, effects: &$1)) }

    #expect(placements == [.top, .left, nil])
  }

  @Test("forAllSpaces: update defaults and every layout, reflowing only visible ones")
  func forAllSpacesUpdateDefaultsAndEveryLayoutReflowingOnlyVisibleOnes() {
    var model = TilingModel.tiling([1, 2], spaceIDs: [10, 11])

    let effects = model.effects {
      $0.setLayoutForSpaces(.master, effects: &$1)
      $0.changeMasterRatioForAllSpaces(.absolute(0.65), effects: &$1)
      $0.setMasterPlacementForAllSpaces(.bottom, effects: &$1)
      $0.setSplitDirectionPreservationForAllSpaces(true, effects: &$1)
    }

    let expectedPlan: [CGWindowID: CGRect] = [
      1: CGRect(x: 0, y: 280, width: 1_000, height: 520),
      2: CGRect(x: 0, y: 0, width: 1_000, height: 280),
    ]
    #expect(effects.first == .cancelAllAnimations)
    #expect(effects.contains(.applyFrames(expectedPlan)))
    #expect(model.layoutPlan(for: layoutID(10)) == expectedPlan)
    for state in [model.defaults, model.layouts[layoutID(11)]] {
      #expect(
        state?.settings
          == TilingLayoutSettings(
            selection: .master,
            masterRatio: 0.65,
            masterPlacement: .bottom,
            splitRatio: 0.5,
            preserveSplitDirections: true
          )
      )
    }
  }

  @Test(
    "layoutPlan: returns no frames for an empty automatic layout",
    arguments: [LayoutSelection.master, .dwindle, .monocle]
  )
  func layoutPlanReturnsNoFramesForAnEmptyAutomaticLayout(selection: LayoutSelection) {
    var model = TilingModel.tiling([], selection: selection)

    #expect(model.layoutPlan(for: layoutID(10)) == [:])
  }

  @Test("layoutPlan: requires a visible Space")
  func layoutPlanRequiresAVisibleSpace() {
    var model = TilingModel.tiling([1], selection: .master, spaceIDs: [10, 11], visibleSpaceID: 11)

    #expect(model.layoutPlan(for: layoutID(10)) == nil)
  }

  @Test(
    "layoutPlan: applies padding while ignoring gaps in single-tile and monocle layouts",
    arguments: [
      (LayoutSelection.master, [CGWindowID(1)]),
      (.dwindle, [1]), (.monocle, [1, 2, 3]),
    ]
  )
  func layoutPlanAppliesPaddingWhileIgnoringGapsInSingleTileAndMonocleLayouts(
    selection: LayoutSelection,
    windowIDs: [CGWindowID]
  ) {
    var model = TilingModel.tiling(
      windowIDs,
      selection: selection,
      visibleFrame: CGRect(x: -300, y: 24, width: 300, height: 200)
    )
    model.spaceSettings.setPadding(SpacePadding(top: 10, bottom: 20, left: 30, right: 40), for: 10)
    model.spaceSettings.setGap(50, for: 10)

    #expect(
      model.layoutPlan(for: layoutID(10))
        == Dictionary(
          uniqueKeysWithValues: windowIDs.map {
            ($0, CGRect(x: -270, y: 34, width: 230, height: 170))
          }
        )
    )
  }

  @Test("recordRefusedFrame: learns a minimum size and reconciles")
  func recordRefusedFrameLearnsAMinimumSizeAndReconciles() {
    var model = TilingModel.tiling([1, 2], selection: .master)
    let target = CGRect(x: 0, y: 0, width: 500, height: 800)

    let ignored = model.effects {
      $0.recordRefusedFrame(
        for: 1,
        target: target,
        actual: CGRect(x: 0, y: 0, width: 501, height: 800),
        effects: &$1
      )
    }
    let learned = model.effects {
      $0.recordRefusedFrame(
        for: 1,
        target: target,
        actual: CGRect(x: 0, y: 0, width: 700, height: 800),
        effects: &$1
      )
    }

    #expect(ignored.isEmpty)
    #expect(
      learned == [
        .log("window minimum size id: 1 700.0x0.0", level: .debug),
        .schedule(.reconcile, after: .zero),
      ])
    #expect(model.minimumSizes == [1: CGSize(width: 700, height: 0)])
  }

  @Test("recordRefusedFrame: waits for a pending dwindle batch before refitting")
  func recordRefusedFrameWaitsForAPendingDwindleBatchBeforeRefitting() {
    var model = TilingModel.tiling([1, 2])
    _ = model.effects { $0.setLayout(.dwindle, for: 10, effects: &$1) }

    let refused = model.effects {
      $0.recordRefusedFrame(
        for: 2,
        target: Self.halves[2]!,
        actual: CGRect(x: 500, y: 0, width: 600, height: 800),
        effects: &$1
      )
    }
    let delivered = model.effects {
      $0.dwindleFramesDelivered(
        layoutID(10), attempt: 0, results: [1: true, 2: false], effects: &$1)
    }

    #expect(refused == [.log("window minimum size id: 2 600.0x0.0", level: .debug)])
    #expect(delivered == [.schedule(.reconcile, after: .zero)])
    #expect(model.dwindleAttempts[layoutID(10)]?.isPending == false)
  }

  @Test(
    "dwindleFramesDelivered: verifies the current attempt and logs unmet frames",
    arguments: [true, false]
  )
  func dwindleFramesDeliveredVerifiesTheCurrentAttemptAndLogsUnmetFrames(reached: Bool) {
    var model = TilingModel.tiling([1, 2])
    _ = model.effects { $0.setLayout(.dwindle, for: 10, effects: &$1) }

    let effects = model.effects {
      $0.dwindleFramesDelivered(
        layoutID(10),
        attempt: 0,
        results: [1: true, 2: reached],
        effects: &$1
      )
    }

    #expect(effects == (reached ? [] : [.log("dwindle layout unsatisfied space=10", level: .warn)]))
    #expect(model.dwindleAttempts[layoutID(10)]?.verified == reached)
    #expect(model.dwindleAttempts[layoutID(10)]?.isPending == false)
  }

  @Test("dwindleFramesDelivered: ignores a superseded attempt")
  func dwindleFramesDeliveredIgnoresASupersededAttempt() {
    var model = TilingModel.tiling([1, 2])
    _ = model.effects { $0.setLayout(.dwindle, for: 10, effects: &$1) }
    _ = model.effects { $0.changeSplitRatio(.absolute(0.8), for: 10, effects: &$1) }
    let before = model

    let effects = model.effects {
      $0.dwindleFramesDelivered(layoutID(10), attempt: 0, results: [1: false], effects: &$1)
    }

    #expect(before.dwindleAttempts[layoutID(10)]?.number == 1)
    #expect(effects.isEmpty)
    #expect(model == before)
  }

  @Test("restoreLayoutSettings: cancels animations only where the selection changes")
  func restoreLayoutSettingsCancelsAnimationsOnlyWhereTheSelectionChanges() {
    var model = TilingModel.tiling([1, 2], selection: .master)
    let saved = TilingLayoutSettings(
      selection: .master,
      masterRatio: 0.7,
      masterPlacement: .left,
      splitRatio: 0.5,
      preserveSplitDirections: false
    )

    var changed = false
    let ratioOnly = model.effects {
      changed = $0.restoreLayoutSettings(defaults: saved, byLayoutID: [:], effects: &$1)
    }
    let unchanged = model.effects {
      _ = $0.restoreLayoutSettings(defaults: saved, byLayoutID: [:], effects: &$1)
    }
    var dwindle = model.defaults
    dwindle.selection = .dwindle
    let selection = model.effects {
      _ = $0.restoreLayoutSettings(
        defaults: saved,
        byLayoutID: [layoutID(10): dwindle.settings],
        effects: &$1
      )
    }

    #expect(changed)
    #expect(ratioOnly.isEmpty)
    #expect(unchanged.isEmpty)
    #expect(selection == [.cancelAnimations([1, 2])])
    #expect(model.layouts[layoutID(10)]?.selection == .dwindle)
    #expect(model.defaults.masterRatio == 0.7)
  }
}
