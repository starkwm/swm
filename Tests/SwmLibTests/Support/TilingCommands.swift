import CoreGraphics
import SwmCore

@testable import SwmLib

/// Named wrappers around `Tiling.send(_:)`, so tests read as the commands they make.
@MainActor
extension Tiling {
  @discardableResult
  func setLayout(_ selection: LayoutSelection, for spaceID: UInt64) -> Bool {
    send(.setLayout(selection, spaceID: spaceID)) == .done
  }

  func setLayoutForSpaces(_ selection: LayoutSelection) {
    send(.setLayout(selection, spaceID: nil))
  }

  @discardableResult
  func changeMasterRatio(_ change: LayoutRatioChange, for spaceID: UInt64) -> Bool {
    send(.changeMasterRatio(change, spaceID: spaceID)) == .done
  }

  func changeMasterRatioForAllSpaces(_ change: LayoutRatioChange) {
    send(.changeMasterRatio(change, spaceID: nil))
  }

  @discardableResult
  func setMasterPlacement(_ placement: MasterPlacement, for spaceID: UInt64) -> Bool {
    send(.setMasterPlacement(placement, spaceID: spaceID)) == .done
  }

  func setMasterPlacementForAllSpaces(_ placement: MasterPlacement) {
    send(.setMasterPlacement(placement, spaceID: nil))
  }

  @discardableResult
  func cycleMasterPlacement(_ direction: CycleDirection, for spaceID: UInt64) -> MasterPlacement? {
    guard
      case .masterPlacement(let placement) = send(
        .cycleMasterPlacement(direction, spaceID: spaceID))
    else { return nil }
    return placement
  }

  @discardableResult
  func changeSplitRatio(_ change: LayoutRatioChange, for spaceID: UInt64) -> Bool {
    send(.changeSplitRatio(change, spaceID: spaceID)) == .done
  }

  func changeSplitRatioForAllSpaces(_ change: LayoutRatioChange) {
    send(.changeSplitRatio(change, spaceID: nil))
  }

  @discardableResult
  func setSplitDirectionPreservation(_ enabled: Bool, for spaceID: UInt64) -> Bool {
    send(.setSplitDirectionPreservation(enabled, spaceID: spaceID)) == .done
  }

  func setSplitDirectionPreservationForAllSpaces(_ enabled: Bool) {
    send(.setSplitDirectionPreservation(enabled, spaceID: nil))
  }

  func reflow(spaceID: UInt64) {
    send(.reflow(spaceID: spaceID))
  }

  func reflowVisibleSpaces() {
    send(.reflow(spaceID: nil))
  }

  @discardableResult
  func swapWindow(_ windowID: CGWindowID, in direction: CardinalDirection) -> Bool {
    send(.swapWindow(windowID, direction)) == .done
  }

  @discardableResult
  func swapWindowInOrder(_ windowID: CGWindowID, in direction: CycleDirection) -> Bool {
    send(.swapWindowInOrder(windowID, direction)) == .done
  }

  @discardableResult
  func swapWindowWithMaster(_ windowID: CGWindowID) -> Bool {
    send(.swapWindowWithMaster(windowID)) == .done
  }

  @discardableResult
  func setWindowLayout(_ selection: WindowLayoutSelection, for windowID: CGWindowID) -> Bool {
    send(.setWindowLayout(selection, windowID)) == .done
  }

  @discardableResult
  func changeDwindleSplitRatio(_ change: LayoutRatioChange, for windowID: CGWindowID) -> CGFloat? {
    guard case .splitRatio(let ratio) = send(.changeDwindleSplitRatio(change, windowID)) else {
      return nil
    }
    return ratio
  }

  @discardableResult
  func toggleDwindleSplit(for windowID: CGWindowID) -> Bool {
    send(.toggleDwindleSplit(windowID)) == .done
  }

  @discardableResult
  func swapDwindleSplit(for windowID: CGWindowID) -> Bool {
    send(.swapDwindleSplit(windowID)) == .done
  }

  func addRule(_ rule: WindowRule) throws {
    var rules = rules
    try rules.appendUniquelyLabeled(rule)
    send(.setRules(rules))
  }

  func removeRule(selector: String) throws {
    var rules = rules
    try rules.remove(selector: selector)
    send(.setRules(rules))
  }

  func removeAllRules() {
    send(.setRules([]))
  }

  func replaceRules(_ rules: [WindowRule]) {
    send(.setRules(rules))
  }
}
