import CoreGraphics

extension TilingModel {
  /// The windows whose current frames a floating swap of `windowID` reads, or `nil` when the
  /// window is tiled or its layout is hidden.
  package func floatingSwapCandidates(for windowID: CGWindowID) -> [CGWindowID]? {
    guard let layoutID = layoutID(of: windowID), let state = layouts[layoutID] else { return nil }
    guard state.selection == .float || isFloatingOverride(windowID) else { return nil }
    guard topology?.visibleLayoutIDs.contains(layoutID) == true else { return nil }
    return availableWindowIDs(in: state, floating: true)
  }

  /// Swaps a window with its neighbour in `direction`. A floating window trades frames with
  /// its neighbour among `floatingFrames`, the current frames of its swap candidates.
  @discardableResult
  package mutating func swapWindow(
    _ windowID: CGWindowID,
    in direction: CardinalDirection,
    floatingFrames: [CGWindowID: CGRect],
    effects: inout [TilingEffect]
  ) -> Bool {
    guard let layoutID = layoutID(of: windowID), let state = layouts[layoutID] else {
      return false
    }
    if state.selection == .float || isFloatingOverride(windowID) {
      guard topology?.visibleLayoutIDs.contains(layoutID) == true,
        let sourceFrame = floatingFrames[windowID],
        let neighborWindowID = direction.neighbor(of: windowID, in: floatingFrames),
        let neighborFrame = floatingFrames[neighborWindowID]
      else { return false }
      effects.append(.applyFrames([windowID: neighborFrame, neighborWindowID: sourceFrame]))
      return true
    }
    guard let framesByWindowID = layoutPlan(for: layoutID),
      let neighborWindowID = direction.neighbor(of: windowID, in: framesByWindowID)
    else { return false }
    return mutateTree(containing: windowID, focus: true, effects: &effects) {
      $0.swap(windowID, with: neighborWindowID)
    }
  }

  @discardableResult
  package mutating func swapWindowWithMaster(
    _ windowID: CGWindowID,
    effects: inout [TilingEffect]
  ) -> Bool {
    guard let masterWindowID = masterWindowID(inLayoutContaining: windowID) else { return false }
    return mutateTree(containing: windowID, requiring: .master, focus: true, effects: &effects) {
      $0.swap(windowID, with: masterWindowID)
    }
  }

  package func masterWindowID(inLayoutContaining windowID: CGWindowID) -> CGWindowID? {
    guard let layoutID = layoutID(of: windowID) else { return nil }
    guard let state = layouts[layoutID], state.selection == .master else { return nil }
    return activeTree(of: state)?.windowIDs.first
  }

  /// Records the user's float or tile choice for a window, returning its layout, or `nil` when
  /// the window is not in exactly one layout. Reconcile then applies the choice.
  package mutating func setWindowLayout(
    _ selection: WindowLayoutSelection,
    for windowID: CGWindowID,
    effects: inout [TilingEffect]
  ) -> TilingLayoutID? {
    guard let topology, topology.normalSpaceIDs(for: windowID).count == 1 else { return nil }
    guard let layoutID = layoutID(of: windowID) else { return nil }

    effects.append(.cancelAnimations([windowID]))
    let shouldFloat: Bool
    switch selection {
    case .float: shouldFloat = true
    case .tile: shouldFloat = false
    case .toggle: shouldFloat = !isFloatingOverride(windowID)
    }
    windows[windowID, default: WindowRecord()].manualFloating = shouldFloat
    if shouldFloat, layouts[layoutID]?.focusedWindowID == windowID {
      layouts[layoutID]?.focusedWindowID = nil
    }
    return layoutID
  }

  package func cycledWindowID(
    from windowID: CGWindowID?,
    in direction: CycleDirection,
    fallbackSpaceID: UInt64? = nil
  ) -> CGWindowID? {
    let sourceLayoutID = windowID.flatMap { windowID in
      layoutID(of: windowID)
        ?? windows[windowID]?.fixedSizeLayoutID.flatMap {
          layouts[$0]?.selection == .float ? $0 : nil
        }
    }
    guard
      let layoutID = sourceLayoutID
        ?? fallbackSpaceID.flatMap({ spaceID in
          layoutIDs(for: spaceID).first { topology?.visibleLayoutIDs.contains($0) == true }
        })
    else { return nil }
    guard let state = layouts[layoutID] else { return nil }
    var windowIDs = availableWindowIDs(in: state, floating: false)
    if state.selection == .float {
      windowIDs += windows.filter { $0.value.fixedSizeLayoutID == layoutID }.keys.sorted()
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
  package mutating func swapWindowInOrder(
    _ windowID: CGWindowID,
    in direction: CycleDirection,
    effects: inout [TilingEffect]
  ) -> Bool {
    guard let neighborWindowID = cycledWindowID(from: windowID, in: direction) else {
      return false
    }
    return mutateTree(containing: windowID, focus: true, effects: &effects) {
      $0.swap(windowID, with: neighborWindowID)
    }
  }

  @discardableResult
  package mutating func changeDwindleSplitRatio(
    _ change: LayoutRatioChange,
    for windowID: CGWindowID,
    effects: inout [TilingEffect]
  ) -> CGFloat? {
    var ratio: CGFloat?
    let hiddenWindowIDs = hiddenWindowIDs(inLayoutContaining: windowID)
    mutateTree(containing: windowID, requiring: .dwindle, effects: &effects) {
      ratio = $0.changeSplitRatio(change, containing: windowID, hiding: hiddenWindowIDs)
      return ratio != nil
    }
    return ratio
  }

  @discardableResult
  package mutating func toggleDwindleSplit(
    for windowID: CGWindowID,
    effects: inout [TilingEffect]
  ) -> Bool {
    guard !isFloatingOverride(windowID) else { return false }
    guard let layoutID = layoutID(of: windowID) else { return false }
    guard let state = layouts[layoutID], state.preserveSplitDirections else { return false }
    guard let context = dwindleContext(layoutID) else { return false }
    let hiddenWindowIDs = hiddenWindowIDs(in: state)
    return mutateTree(containing: windowID, requiring: .dwindle, effects: &effects) { tree in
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
  package mutating func swapDwindleSplit(
    for windowID: CGWindowID,
    effects: inout [TilingEffect]
  ) -> Bool {
    let hiddenWindowIDs = hiddenWindowIDs(inLayoutContaining: windowID)
    return mutateTree(containing: windowID, requiring: .dwindle, effects: &effects) {
      $0.swapSplit(containing: windowID, hiding: hiddenWindowIDs)
    }
  }

  @discardableResult
  private mutating func mutateTree(
    containing windowID: CGWindowID,
    requiring selection: LayoutSelection? = nil,
    focus: Bool = false,
    effects: inout [TilingEffect],
    _ mutation: (inout TilingTree) -> Bool
  ) -> Bool {
    guard !isFloatingOverride(windowID) else { return false }
    guard let layoutID = layoutID(of: windowID) else { return false }
    guard var state = layouts[layoutID], state.selection != .float else { return false }
    if let selection, state.selection != selection { return false }
    guard var tree = state.tree, mutation(&tree) else { return false }

    retryDwindle([layoutID], effects: &effects)
    state.tree = tree
    if focus { state.focusedWindowID = windowID }
    layouts[layoutID] = state
    applyPlans(for: [layoutID], effects: &effects)
    return true
  }
}
