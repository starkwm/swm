import CoreGraphics
import SwmCore

extension Tiling {
  @discardableResult
  func swapWindow(_ windowID: CGWindowID, in direction: CardinalDirection) -> Bool {
    guard let layoutID = model.layoutID(of: windowID) else { return false }
    guard let state = model.layouts[layoutID] else { return false }
    if state.selection == .float || model.isFloatingOverride(windowID) {
      return swapFloatingWindow(windowID, in: direction, layoutID: layoutID, state: state)
    }
    guard let framesByWindowID = layoutPlan(for: layoutID) else { return false }
    guard let neighborWindowID = direction.neighbor(of: windowID, in: framesByWindowID) else {
      return false
    }
    return mutateTree(containing: windowID, focus: true) {
      $0.swap(windowID, with: neighborWindowID)
    }
  }

  @discardableResult
  func swapWindowWithMaster(_ windowID: CGWindowID) -> Bool {
    guard let masterWindowID = masterWindowID(inLayoutContaining: windowID) else { return false }
    return mutateTree(containing: windowID, requiring: .master, focus: true) {
      $0.swap(windowID, with: masterWindowID)
    }
  }

  func masterWindowID(inLayoutContaining windowID: CGWindowID) -> CGWindowID? {
    guard let layoutID = model.layoutID(of: windowID) else { return nil }
    guard let state = model.layouts[layoutID], state.selection == .master else { return nil }
    return model.activeTree(of: state)?.windowIDs.first
  }

  @discardableResult
  func setWindowLayout(_ selection: WindowLayoutSelection, for windowID: CGWindowID) -> Bool {
    guard let topology = model.topology else { return false }
    guard topology.normalSpaceIDs(for: windowID).count == 1 else { return false }
    guard let layoutID = model.layoutID(of: windowID) else { return false }

    cancelAnimation(for: windowID)
    let shouldFloat: Bool
    switch selection {
    case .float: shouldFloat = true
    case .tile: shouldFloat = false
    case .toggle: shouldFloat = !model.isFloatingOverride(windowID)
    }
    model.windows[windowID, default: WindowRecord()].manualFloating = shouldFloat
    if shouldFloat, model.layouts[layoutID]?.focusedWindowID == windowID {
      model.layouts[layoutID]?.focusedWindowID = nil
    }
    reconcile()
    let refreshedLayoutID = model.layoutID(of: windowID)
    applyPlans(for: Set([layoutID, refreshedLayoutID].compactMap { $0 }).sorted())
    return true
  }

  func cycledWindowID(
    from windowID: CGWindowID?,
    in direction: CycleDirection,
    fallbackSpaceID: UInt64? = nil
  ) -> CGWindowID? {
    let sourceLayoutID = windowID.flatMap { windowID in
      model.layoutID(of: windowID)
        ?? model.windows[windowID]?.fixedSizeLayoutID.flatMap {
          model.layouts[$0]?.selection == .float ? $0 : nil
        }
    }
    guard
      let layoutID = sourceLayoutID
        ?? fallbackSpaceID.flatMap({ spaceID in
          layoutIDs(for: spaceID).first {
            model.topology?.visibleLayoutIDs.contains($0) == true
          }
        })
    else { return nil }
    guard let state = model.layouts[layoutID] else { return nil }
    var windowIDs = model.availableWindowIDs(in: state, floating: false)
    if state.selection == .float {
      windowIDs += model.windows.filter { $0.value.fixedSizeLayoutID == layoutID }.keys.sorted()
    }
    guard let windowID, sourceLayoutID != nil else {
      return direction == .next ? windowIDs.first : windowIDs.last
    }
    guard windowIDs.count > 1, let index = windowIDs.firstIndex(of: windowID) else { return nil }

    switch direction {
    case .next:
      return windowIDs[(index + 1) % windowIDs.count]
    case .prev:
      return windowIDs[(index - 1 + windowIDs.count) % windowIDs.count]
    }
  }

  @discardableResult
  func swapWindowInOrder(_ windowID: CGWindowID, in direction: CycleDirection) -> Bool {
    guard let neighborWindowID = cycledWindowID(from: windowID, in: direction) else {
      return false
    }
    return mutateTree(containing: windowID, focus: true) {
      $0.swap(windowID, with: neighborWindowID)
    }
  }

  @discardableResult
  func changeDwindleSplitRatio(
    _ change: LayoutRatioChange,
    for windowID: CGWindowID
  ) -> CGFloat? {
    var ratio: CGFloat?
    let hiddenWindowIDs = model.hiddenWindowIDs(inLayoutContaining: windowID)
    _ = mutateTree(containing: windowID, requiring: .dwindle) {
      ratio = $0.changeSplitRatio(change, containing: windowID, hiding: hiddenWindowIDs)
      return ratio != nil
    }
    return ratio
  }

  @discardableResult
  func toggleDwindleSplit(for windowID: CGWindowID) -> Bool {
    guard !model.isFloatingOverride(windowID) else { return false }
    guard let layoutID = model.layoutID(of: windowID) else { return false }
    guard let state = model.layouts[layoutID], state.preserveSplitDirections else { return false }
    guard let context = model.dwindleContext(layoutID) else { return false }
    let hiddenWindowIDs = model.hiddenWindowIDs(in: state)
    return mutateTree(containing: windowID, requiring: .dwindle) { tree in
      tree =
        DwindleLayout().resolvingSplitDirections(
          in: tree,
          bounds: context.bounds,
          settings: context.settings,
          hiding: hiddenWindowIDs
        ) ?? tree
      return tree.toggleSplitDirection(containing: windowID, hiding: hiddenWindowIDs)
    }
  }

  @discardableResult
  func swapDwindleSplit(for windowID: CGWindowID) -> Bool {
    let hiddenWindowIDs = model.hiddenWindowIDs(inLayoutContaining: windowID)
    return mutateTree(containing: windowID, requiring: .dwindle) {
      $0.swapSplit(containing: windowID, hiding: hiddenWindowIDs)
    }
  }

  private func mutateTree(
    containing windowID: CGWindowID,
    requiring selection: LayoutSelection? = nil,
    focus: Bool = false,
    _ mutation: (inout TilingTree) -> Bool
  ) -> Bool {
    guard !model.isFloatingOverride(windowID) else { return false }
    guard let layoutID = model.layoutID(of: windowID) else { return false }
    guard var state = model.layouts[layoutID], state.selection != .float else { return false }
    if let selection, state.selection != selection { return false }
    guard var tree = state.tree, mutation(&tree) else { return false }

    retryDwindle([layoutID])
    state.tree = tree
    if focus { state.focusedWindowID = windowID }
    model.layouts[layoutID] = state
    applyPlans(for: [layoutID])
    return true
  }

  private func swapFloatingWindow(
    _ windowID: CGWindowID,
    in direction: CardinalDirection,
    layoutID: TilingLayoutID,
    state: TilingLayoutState
  ) -> Bool {
    guard model.topology?.visibleLayoutIDs.contains(layoutID) == true else { return false }
    guard let frameReconciler else { return false }

    let framesByWindowID = frameReconciler.frames(
      for: model.availableWindowIDs(in: state, floating: true)
    )
    guard
      let sourceFrame = framesByWindowID[windowID],
      let neighborWindowID = direction.neighbor(of: windowID, in: framesByWindowID),
      let neighborFrame = framesByWindowID[neighborWindowID]
    else {
      return false
    }

    frameReconciler.apply([
      windowID: neighborFrame,
      neighborWindowID: sourceFrame,
    ])
    return true
  }
}
