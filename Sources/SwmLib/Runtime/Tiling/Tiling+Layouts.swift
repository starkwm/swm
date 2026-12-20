import CoreGraphics
import SwmCore

extension Tiling {
  @discardableResult
  func setLayout(_ selection: LayoutSelection, for spaceID: UInt64) -> Bool {
    update { $0.setLayout(selection, for: spaceID, effects: &$1) }
  }

  func setLayoutForSpaces(_ selection: LayoutSelection) {
    update { $0.setLayoutForSpaces(selection, effects: &$1) }
  }

  @discardableResult
  func changeMasterRatio(_ change: LayoutRatioChange, for spaceID: UInt64) -> Bool {
    update { $0.changeMasterRatio(change, for: spaceID, effects: &$1) }
  }

  func changeMasterRatioForAllSpaces(_ change: LayoutRatioChange) {
    update { $0.changeMasterRatioForAllSpaces(change, effects: &$1) }
  }

  @discardableResult
  func setMasterPlacement(_ placement: MasterPlacement, for spaceID: UInt64) -> Bool {
    update { $0.setMasterPlacement(placement, for: spaceID, effects: &$1) }
  }

  @discardableResult
  func cycleMasterPlacement(
    _ direction: CycleDirection,
    for spaceID: UInt64
  ) -> MasterPlacement? {
    update { $0.cycleMasterPlacement(direction, for: spaceID, effects: &$1) }
  }

  func setMasterPlacementForAllSpaces(_ placement: MasterPlacement) {
    update { $0.setMasterPlacementForAllSpaces(placement, effects: &$1) }
  }

  @discardableResult
  func changeSplitRatio(_ change: LayoutRatioChange, for spaceID: UInt64) -> Bool {
    update { $0.changeSplitRatio(change, for: spaceID, effects: &$1) }
  }

  func changeSplitRatioForAllSpaces(_ change: LayoutRatioChange) {
    update { $0.changeSplitRatioForAllSpaces(change, effects: &$1) }
  }

  @discardableResult
  func setSplitDirectionPreservation(_ enabled: Bool, for spaceID: UInt64) -> Bool {
    update { $0.setSplitDirectionPreservation(enabled, for: spaceID, effects: &$1) }
  }

  func setSplitDirectionPreservationForAllSpaces(_ enabled: Bool) {
    update { $0.setSplitDirectionPreservationForAllSpaces(enabled, effects: &$1) }
  }

  func reflow(spaceID: UInt64) {
    update { $0.reflow(spaceID: spaceID, effects: &$1) }
  }

  func reflowVisibleSpaces() {
    update { $0.reflowVisibleSpaces(effects: &$1) }
  }

  func applyPlans(for layoutIDs: some Sequence<TilingLayoutID>) {
    update { $0.applyPlans(for: layoutIDs, effects: &$1) }
  }

  func recordRefusedFrame(for windowID: CGWindowID, target: CGRect, actual: CGRect) {
    update { $0.recordRefusedFrame(for: windowID, target: target, actual: actual, effects: &$1) }
  }

  func retryDwindle(_ ids: some Sequence<TilingLayoutID>) {
    update { $0.retryDwindle(ids, effects: &$1) }
  }
}
