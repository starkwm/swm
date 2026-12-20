import CoreGraphics
import SwmCore

extension Tiling {
  /// Describes each way the tiling state disagrees with itself or with the live windows.
  ///
  /// A completed reconcile leaves no violations. Layout trees hold only live windows, every
  /// tree leaf maps back to its layout, and only live windows have records.
  func invariantViolations(liveWindowIDs: Set<CGWindowID>) -> [String] {
    var violations = [String]()
    for (layoutID, state) in model.layouts {
      let treeIDs = Set(state.tree?.windowIDs ?? [])
      for windowID in treeIDs.subtracting(liveWindowIDs).sorted() {
        violations.append("layout \(layoutID) holds closed window \(windowID)")
      }
      for windowID in treeIDs.sorted() where model.layoutID(of: windowID) != layoutID {
        violations.append("window \(windowID) in layout \(layoutID) maps to another layout")
      }
      for windowID in state.omittedWindowIDs.subtracting(treeIDs).sorted() {
        violations.append("layout \(layoutID) omits window \(windowID) outside its tree")
      }
      if let focusedWindowID = state.focusedWindowID, !treeIDs.contains(focusedWindowID) {
        violations.append("layout \(layoutID) focuses window \(focusedWindowID) outside its tree")
      }
    }
    for (windowID, record) in model.windows.sorted(by: { $0.key < $1.key }) {
      if !liveWindowIDs.contains(windowID) {
        violations.append("record kept for closed window \(windowID)")
      }
      if let layoutID = record.layoutID,
        model.layouts[layoutID]?.tree?.windowIDs.contains(windowID) != true
      {
        violations.append("window \(windowID) maps to layout \(layoutID) without a leaf there")
      }
    }
    for layoutID in model.dwindleAttempts.keys.sorted() where model.layouts[layoutID] == nil {
      violations.append("dwindle attempt for removed layout \(layoutID)")
    }
    return violations
  }
}
