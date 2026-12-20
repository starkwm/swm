import CoreGraphics

@testable import SwmCore

let displayFrame = CGRect(x: 0, y: 0, width: 1_000, height: 800)

func layoutID(_ spaceID: UInt64) -> TilingLayoutID {
  TilingLayoutID(spaceID: spaceID, displayID: "display")
}

extension TilingModel {
  /// A model with one display showing `visibleSpaceID`, whose first Space holds `windowIDs`
  /// in layout order. Every Space starts with `selection`.
  static func tiling(
    _ windowIDs: [CGWindowID],
    selection: LayoutSelection = .float,
    spaceIDs: [UInt64] = [10],
    visibleSpaceID: UInt64 = 10,
    visibleFrame: CGRect = displayFrame
  ) -> TilingModel {
    var model = TilingModel()
    model.topology = SpaceTopology(
      spacesByID: Dictionary(
        uniqueKeysWithValues: spaceIDs.map {
          ($0, SpaceTopologyDescriptor(id: $0, displayID: "display", type: .normal))
        }
      ),
      visibleSpaceIDByDisplayID: ["display": visibleSpaceID],
      spaceIDsByWindowID: Dictionary(
        uniqueKeysWithValues: windowIDs.map { ($0, Set([spaceIDs[0]])) }
      ),
      displaysByID: ["display": SpaceTopologyDisplay(visibleFrame: visibleFrame)]
    )
    model.defaults.selection = selection
    for spaceID in spaceIDs {
      var state = model.defaults
      if spaceID == spaceIDs[0] { state.tree = tilingTree(windowIDs) }
      model.layouts[SwmCoreTests.layoutID(spaceID)] = state
    }
    for windowID in windowIDs {
      model.windows[windowID, default: WindowRecord()].layoutID = SwmCoreTests.layoutID(spaceIDs[0])
    }
    return model
  }

  /// Calls `body` and returns the effects it asked for.
  mutating func effects(of body: (inout TilingModel, inout [TilingEffect]) -> Void)
    -> [TilingEffect]
  {
    var effects = [TilingEffect]()
    body(&self, &effects)
    return effects
  }
}
