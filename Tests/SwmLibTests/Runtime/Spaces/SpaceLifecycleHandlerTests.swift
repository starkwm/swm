import CoreGraphics
import SwmCore
import Testing

@testable import SwmLib

@Suite("SpaceLifecycleHandler")
@MainActor
struct SpaceLifecycleHandlerTests {
  @Test("refresh: reconciles layouts and removes stale settings without changing focus history")
  func refreshReconcilesLayoutsAndRemovesStaleSettingsWithoutChangingFocusHistory() {
    let spaces = Spaces(activeSpaceID: 33)
    var visibleFrame = CGRect(x: 0, y: 0, width: 1_000, height: 800)
    let tiling = Tiling(
      snapshot: {
        TilingReconciliationSnapshot(
          windows: [window(id: 1)],
          topology: SpaceTopology(
            spacesByID: [
              11: SpaceTopologyDescriptor(id: 11, displayID: "display", type: .normal),
              33: SpaceTopologyDescriptor(id: 33, displayID: "display", type: .normal),
            ],
            visibleSpaceIDByDisplayID: ["display": 11],
            spaceIDsByWindowID: [1: [11]],
            displaysByID: ["display": SpaceTopologyDisplay(visibleFrame: visibleFrame)]
          )
        )
      },
      spaces: spaces
    )
    tiling.activeSpaceDidChange(to: 11)
    tiling.model.spaceSettings.updateAll { $0.gap = 5 }
    tiling.model.spaceSettings.setGap(10, for: 33)
    tiling.model.spaceSettings.setGap(20, for: 99)
    tiling.initialize()
    #expect(tiling.setLayout(.master, for: 11))
    #expect(tiling.layoutPlan(for: layoutID(11)) == [1: visibleFrame])
    let handler = SpaceLifecycleHandler(
      windows: Windows(workspace: Workspace(), focusedWindowID: nil),
      tiling: tiling
    )

    visibleFrame.size.width = 800
    handler.refresh()

    #expect(tiling.layoutPlan(for: layoutID(11)) == [1: visibleFrame])
    #expect(tiling.model.spaceSettings.settings(for: 99).gap == 5)
    #expect(tiling.model.spaceSettings.settings(for: 33).gap == 10)
    #expect(tiling.model.activeSpace.current == 11)
    #expect(tiling.model.activeSpace.last == 33)
  }

  @Test("unavailable change: clears focus tracking until reconciliation reads the active Space")
  func unavailableChangeClearsFocusTrackingUntilReconciliationReadsTheActiveSpace() {
    let spaces = Spaces(activeSpaceID: 33)
    var topology: SpaceTopology?
    let tiling = Tiling(
      snapshot: { TilingReconciliationSnapshot(windows: [], topology: topology) },
      spaces: spaces
    )
    tiling.activeSpaceDidChange(to: 11)
    let handler = SpaceLifecycleHandler(
      windows: Windows(workspace: Workspace(), focusedWindowID: nil),
      tiling: tiling
    )

    handler.handle(.unavailable)

    #expect(tiling.model.activeSpace.current == nil)
    #expect(tiling.model.activeSpace.last == 33)

    topology = SpaceTopology(
      spacesByID: [11: SpaceTopologyDescriptor(id: 11, displayID: "display", type: .normal)],
      visibleSpaceIDByDisplayID: ["display": 11],
      spaceIDsByWindowID: [:],
      displaysByID: [:],
      activeSpaceID: 11
    )
    handler.refresh()

    #expect(tiling.model.activeSpace.current == 11)
    #expect(tiling.model.activeSpace.last == 33)
  }
}
