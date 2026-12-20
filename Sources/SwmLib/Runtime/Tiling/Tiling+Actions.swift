import CoreGraphics
import SwmCore

extension Tiling {
  @discardableResult
  func swapWindow(_ windowID: CGWindowID, in direction: CardinalDirection) -> Bool {
    let floatingFrames =
      model.floatingSwapCandidates(for: windowID).flatMap { frameReconciler?.frames(for: $0) }
      ?? [:]
    return update {
      $0.swapWindow(windowID, in: direction, floatingFrames: floatingFrames, effects: &$1)
    }
  }

  @discardableResult
  func swapWindowWithMaster(_ windowID: CGWindowID) -> Bool {
    update { $0.swapWindowWithMaster(windowID, effects: &$1) }
  }

  func masterWindowID(inLayoutContaining windowID: CGWindowID) -> CGWindowID? {
    model.masterWindowID(inLayoutContaining: windowID)
  }

  /// Floats or tiles a window, then reconciles and reflows the layouts it left and joined.
  @discardableResult
  func setWindowLayout(_ selection: WindowLayoutSelection, for windowID: CGWindowID) -> Bool {
    guard let layoutID = update({ $0.setWindowLayout(selection, for: windowID, effects: &$1) })
    else { return false }

    reconcile()
    update {
      let layoutIDs = Set([layoutID, $0.layoutID(of: windowID)].compactMap { $0 })
      $0.applyPlans(for: layoutIDs.sorted(), effects: &$1)
    }
    return true
  }

  func cycledWindowID(
    from windowID: CGWindowID?,
    in direction: CycleDirection,
    fallbackSpaceID: UInt64? = nil
  ) -> CGWindowID? {
    model.cycledWindowID(from: windowID, in: direction, fallbackSpaceID: fallbackSpaceID)
  }

  @discardableResult
  func swapWindowInOrder(_ windowID: CGWindowID, in direction: CycleDirection) -> Bool {
    update { $0.swapWindowInOrder(windowID, in: direction, effects: &$1) }
  }

  @discardableResult
  func changeDwindleSplitRatio(
    _ change: LayoutRatioChange,
    for windowID: CGWindowID
  ) -> CGFloat? {
    update { $0.changeDwindleSplitRatio(change, for: windowID, effects: &$1) }
  }

  @discardableResult
  func toggleDwindleSplit(for windowID: CGWindowID) -> Bool {
    update { $0.toggleDwindleSplit(for: windowID, effects: &$1) }
  }

  @discardableResult
  func swapDwindleSplit(for windowID: CGWindowID) -> Bool {
    update { $0.swapDwindleSplit(for: windowID, effects: &$1) }
  }
}
