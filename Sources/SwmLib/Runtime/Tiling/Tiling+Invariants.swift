import CoreGraphics

extension Tiling {
  /// Describes each way the tiling state disagrees with itself or with the live windows.
  ///
  /// A completed reconcile leaves no violations. Layout trees hold only live windows, every
  /// tree leaf maps back to its layout, and per-window state holds only live windows.
  func invariantViolations(liveWindowIDs: Set<CGWindowID>) -> [String] {
    var violations = [String]()

    for (layoutID, state) in layoutsByID {
      let treeIDs = Set(state.tree?.windowIDs ?? [])
      for windowID in treeIDs.subtracting(liveWindowIDs).sorted() {
        violations.append("layout \(layoutID) holds closed window \(windowID)")
      }
      for windowID in treeIDs.sorted() where layoutIDByWindowID[windowID] != layoutID {
        violations.append("window \(windowID) in layout \(layoutID) maps to another layout")
      }
      for windowID in state.omittedWindowIDs.subtracting(treeIDs).sorted() {
        violations.append("layout \(layoutID) omits window \(windowID) outside its tree")
      }
      if let focusedWindowID = state.focusedWindowID, !treeIDs.contains(focusedWindowID) {
        violations.append("layout \(layoutID) focuses window \(focusedWindowID) outside its tree")
      }
    }

    for (windowID, layoutID) in layoutIDByWindowID.sorted(by: { $0.key < $1.key }) {
      if layoutsByID[layoutID]?.tree?.windowIDs.contains(windowID) != true {
        violations.append("window \(windowID) maps to layout \(layoutID) without a leaf there")
      }
    }

    let perWindowStores: [(String, Set<CGWindowID>)] = [
      ("layoutIDByWindowID", Set(layoutIDByWindowID.keys)),
      ("manualFloatingByWindowID", Set(manualFloatingByWindowID.keys)),
      ("floatingOverrideWindowIDs", floatingOverrideWindowIDs),
      ("fixedSizeLayoutIDByWindowID", Set(fixedSizeLayoutIDByWindowID.keys)),
      ("dispositionByWindowID", Set(dispositionByWindowID.keys)),
      ("minimumSizeByWindowID", Set(minimumSizeByWindowID.keys)),
      ("appliedRulePlacements", Set(appliedRulePlacements.keys)),
      ("ruleActionsByWindowID", Set(ruleActionsByWindowID.keys)),
      ("unavailableFactWindowIDs", unavailableFactWindowIDs),
    ]
    for (name, windowIDs) in perWindowStores {
      for windowID in windowIDs.subtracting(liveWindowIDs).sorted() {
        violations.append("\(name) holds closed window \(windowID)")
      }
    }

    for layoutID in dwindleAttempts.keys.sorted() where layoutsByID[layoutID] == nil {
      violations.append("dwindle attempt for removed layout \(layoutID)")
    }

    return violations
  }
}
