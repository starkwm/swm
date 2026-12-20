import CoreGraphics

extension TilingModel {
  package func layoutIDs(for spaceID: UInt64) -> [TilingLayoutID] {
    layouts.keys.filter { $0.spaceID == spaceID }.sorted()
  }

  package func layoutState(for spaceID: UInt64) -> TilingLayoutState? {
    layoutIDs(for: spaceID).first.flatMap { layouts[$0] }
  }

  package func isWindowTiled(_ windowID: CGWindowID) -> Bool {
    guard let layoutID = layoutID(of: windowID) else { return false }
    guard let state = layouts[layoutID], state.selection != .float else { return false }
    return !isFloatingOverride(windowID) && !state.omittedWindowIDs.contains(windowID)
  }

  /// How the last reconcile treated a window, or `nil` when it was not part of it.
  package func tilingStatus(for windowID: CGWindowID) -> WindowDisposition? {
    guard let record = windows[windowID], let disposition = record.disposition else {
      return nil
    }
    guard disposition == .tiled else { return disposition }

    if record.floatingOverride {
      return .floating(record.manualFloating == true ? .manual : .rule)
    }
    guard let layoutID = record.layoutID, let state = layouts[layoutID] else {
      return .pending
    }
    return state.selection == .float ? .floating(.floatLayout) : .tiled
  }

  package func activeTree(of state: TilingLayoutState) -> TilingTree? {
    state.tree?.removing(hiddenWindowIDs(in: state))
  }

  package func hiddenWindowIDs(in state: TilingLayoutState) -> Set<CGWindowID> {
    state.omittedWindowIDs.union(floatingOverrideWindowIDs)
  }

  package func hiddenWindowIDs(inLayoutContaining windowID: CGWindowID) -> Set<CGWindowID> {
    layoutID(of: windowID).flatMap { layouts[$0] }.map(hiddenWindowIDs(in:)) ?? []
  }

  package func availableWindowIDs(in state: TilingLayoutState, floating: Bool) -> [CGWindowID] {
    (state.tree?.windowIDs ?? []).filter { windowID in
      guard !state.omittedWindowIDs.contains(windowID) else { return false }
      return state.selection == .float || isFloatingOverride(windowID) == floating
    }
  }

  /// Whether a layout other than float is in use, so Space membership needs polling.
  package var needsMembershipPolling: Bool {
    defaults.selection != .float || layouts.values.contains { $0.selection != .float }
  }

  package func dwindleContext(_ id: TilingLayoutID) -> DwindleContext? {
    guard let state = layouts[id], state.selection == .dwindle,
      let topology, topology.visibleLayoutIDs.contains(id),
      let display = topology.displaysByID[id.displayID]
    else { return nil }
    let tree = activeTree(of: state)
    let windowIDs = Set(tree?.windowIDs ?? [])
    return DwindleContext(
      tree: tree,
      bounds: display.visibleFrame,
      settings: spaceSettings.settings(for: id.spaceID),
      minimumSizes: minimumSizes.filter { windowIDs.contains($0.key) }
    )
  }
}
