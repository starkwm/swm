import CoreGraphics

/// What the first step of a reconcile resolved, for the step that follows rule placement.
package struct ReconcileStart: Equatable {
  /// What the rules ask of each window in the snapshot.
  package let actions: [CGWindowID: WindowRuleActions]

  /// The windows that floated over their layouts before the rules were resolved.
  package let previousFloatingWindowIDs: Set<CGWindowID>
}

extension TilingModel {
  /// Starts a reconcile: resolves what the rules ask of each window and which windows float.
  ///
  /// Rule placements run next, then ``reconcile(_:windows:topology:placedWindowIDs:movingWindowIDs:effects:)``
  /// with a snapshot taken after them.
  package mutating func beginReconcile(
    windows snapshots: [TilingWindowSnapshot],
    topology: SpaceTopology
  ) -> ReconcileStart {
    if let activeSpaceID = topology.activeSpaceID, activeSpace.current == nil {
      activeSpace.update(to: activeSpaceID)
    }
    let previousFloatingWindowIDs = floatingOverrideWindowIDs
    let actions = Dictionary(
      uniqueKeysWithValues: snapshots.map { ($0.id, WindowRuleActions.resolve(rules, for: $0)) }
    )
    set(\.ruleActions, to: actions)
    set(
      \.floatingOverride,
      for: Set(
        snapshots.filter {
          windows[$0.id]?.manualFloating ?? (actions[$0.id]?.manage == false)
        }.map(\.id)
      )
    )
    return ReconcileStart(actions: actions, previousFloatingWindowIDs: previousFloatingWindowIDs)
  }

  /// Fits the layouts to a snapshot of the live windows and Spaces.
  ///
  /// - Parameters:
  ///   - placedWindowIDs: Windows rule placements moved, whose layouts are read again.
  ///   - movingWindowIDs: Windows moving to a rule's Space, which stay out of their layouts.
  package mutating func reconcile(
    _ start: ReconcileStart,
    windows snapshots: [TilingWindowSnapshot],
    topology: SpaceTopology,
    placedWindowIDs: Set<CGWindowID>,
    movingWindowIDs: Set<CGWindowID>,
    effects: inout [TilingEffect]
  ) {
    let snapshots = snapshots.sorted { $0.id < $1.id }
    let liveIDs = Set(snapshots.map(\.id))
    for windowID in placedWindowIDs { windows[windowID]?.layoutID = nil }
    spaceSettings.retain(for: Set(topology.spacesByID.keys))
    let availableLayoutIDs = topology.layoutIDs
    let previousLayoutsByID = layouts
    let resolvedSpaceIDs = Set(availableLayoutIDs.map(\.spaceID))
    let unresolvedSpaceIDs = Set(
      topology.spacesByID.values
        .filter { $0.type == .normal && !resolvedSpaceIDs.contains($0.id) }
        .map(\.id)
    )
    let retainedLayoutIDs = availableLayoutIDs.union(
      previousLayoutsByID.keys.filter { unresolvedSpaceIDs.contains($0.spaceID) }
    )

    layouts = layouts.filter { retainedLayoutIDs.contains($0.key) }
    for layoutID in availableLayoutIDs where layouts[layoutID] == nil {
      layouts[layoutID] = initialState(for: layoutID, previousLayoutsByID: previousLayoutsByID)
    }

    var retainedWindowIDsByLayoutID = [TilingLayoutID: Set<CGWindowID>]()
    var omittedWindowIDsByLayoutID = [TilingLayoutID: Set<CGWindowID>]()
    var newLayoutIDByWindowID = [CGWindowID: TilingLayoutID]()
    var fixedSizeLayoutIDByWindowID = [CGWindowID: TilingLayoutID]()
    var dispositionByWindowID = [CGWindowID: WindowDisposition]()

    for window in snapshots {
      if movingWindowIDs.contains(window.id) {
        if let layoutID = layoutID(of: window.id), retainedLayoutIDs.contains(layoutID) {
          retainedWindowIDsByLayoutID[layoutID, default: []].insert(window.id)
          omittedWindowIDsByLayoutID[layoutID, default: []].insert(window.id)
          newLayoutIDByWindowID[window.id] = layoutID
        }
        continue
      }
      let disposition = WindowEligibilityPolicy.disposition(
        for: window,
        topology: topology,
        allowsDialogTiling: start.actions[window.id]?.manage == true
      )
      dispositionByWindowID[window.id] =
        disposition == .tiled && window.isMinimized ? .excluded(.minimized) : disposition
      let placement: (layoutID: TilingLayoutID, isOmitted: Bool)

      switch disposition {
      case .floating(.notResizable), .floating(.dialog):
        if !window.isMinimized,
          let layoutID = topology.layoutID(for: window.id, on: window.displayID)
        {
          fixedSizeLayoutIDByWindowID[window.id] = layoutID
        }
        continue

      case .tiled:
        if let layoutID = topology.layoutID(for: window.id, on: window.displayID) {
          placement = (layoutID, window.isMinimized)
        } else if let layoutID = layoutID(of: window.id), retainedLayoutIDs.contains(layoutID) {
          placement = (layoutID, true)
        } else {
          continue
        }

      case .excluded(.nativeFullscreen), .pending:
        guard let layoutID = layoutID(of: window.id), retainedLayoutIDs.contains(layoutID) else {
          continue
        }
        placement = (layoutID, true)

      case .floating, .excluded:
        continue
      }

      retainedWindowIDsByLayoutID[placement.layoutID, default: []].insert(window.id)
      if placement.isOmitted {
        omittedWindowIDsByLayoutID[placement.layoutID, default: []].insert(window.id)
      }
      newLayoutIDByWindowID[window.id] = placement.layoutID
    }

    set(\.disposition, to: dispositionByWindowID)
    set(\.fixedSizeLayoutID, to: fixedSizeLayoutIDByWindowID)

    let floatingIDs = floatingOverrideWindowIDs
    for layoutID in retainedLayoutIDs {
      guard var state = layouts[layoutID] else { continue }
      let desiredWindowIDs = retainedWindowIDsByLayoutID[layoutID] ?? []

      let retainedWindowIDs = Set(state.tree?.windowIDs ?? [])
      let removedWindowIDs = retainedWindowIDs.subtracting(desiredWindowIDs)
      if !removedWindowIDs.isEmpty {
        state.tree = state.tree?.removing(removedWindowIDs)
      }

      if let focusedWindowID = state.focusedWindowID,
        !desiredWindowIDs.contains(focusedWindowID) || floatingIDs.contains(focusedWindowID)
      {
        state.focusedWindowID = nil
      }

      var insertionAnchor = state.focusedWindowID
      for windowID in desiredWindowIDs.sorted() where !retainedWindowIDs.contains(windowID) {
        if var tree = state.tree {
          tree.insert(windowID, beside: insertionAnchor, ratio: state.splitRatio)
          state.tree = tree
        } else {
          state.tree = .leaf(windowID)
        }
        insertionAnchor = windowID
      }

      state.omittedWindowIDs = omittedWindowIDsByLayoutID[layoutID] ?? []
      layouts[layoutID] = state
    }

    let previousLayoutIDByWindowID = windows.compactMapValues(\.layoutID)
    if let previous = self.topology,
      previous.displaysByID != topology.displaysByID
        || previous.visibleSpaceIDByDisplayID != topology.visibleSpaceIDByDisplayID
        || previous.spacesByID != topology.spacesByID
    {
      effects.append(.cancelAllAnimations)
    } else {
      let previousMembership = self.topology?.spaceIDsByWindowID ?? [:]
      let changedIDs = Set(previousLayoutIDByWindowID.keys).union(newLayoutIDByWindowID.keys)
        .union(liveIDs).union(previousMembership.keys)
        .filter {
          previousLayoutIDByWindowID[$0] != newLayoutIDByWindowID[$0]
            || previousMembership[$0] != topology.spaceIDsByWindowID[$0]
            || !liveIDs.contains($0)
            || start.previousFloatingWindowIDs.contains($0) != floatingIDs.contains($0)
        }
      effects.append(.cancelAnimations(changedIDs))
    }
    let omittedIDs = Set(layouts.values.flatMap(\.omittedWindowIDs))
      .union(snapshots.filter(\.isMinimized).map(\.id))
    effects.append(.retainAnimatedWindows(liveIDs.subtracting(omittedIDs)))
    self.topology = topology
    set(\.layoutID, to: newLayoutIDByWindowID)
    if let windowID = pendingFocusedWindowID {
      pendingFocusedWindowID = nil
      if liveIDs.contains(windowID) {
        windowDidFocus(windowID)
      }
    }
    for (id, attempt) in dwindleAttempts where dwindleContext(id) != attempt.context {
      effects.append(.cancelAnimations(Set(attempt.context.tree?.windowIDs ?? [])))
      dwindleAttempts.removeValue(forKey: id)
    }
    let unavailableIDs = Set(snapshots.filter(\.hasUnavailableFacts).map(\.id))
    if unavailableIDs != unavailableFactWindowIDs {
      set(\.factsUnavailable, for: unavailableIDs)
      factRetry = FactRetryState()
    }
    retainWindows(liveIDs)
  }

  /// Forgets the topology while the window server cannot report it, keeping the layouts.
  package mutating func suspendTopology(effects: inout [TilingEffect]) {
    cancelAllAnimations(effects: &effects)
    topology = nil
  }

  /// Makes a focused window the insertion point for new windows in its layout.
  package mutating func windowDidFocus(_ windowID: CGWindowID) {
    pendingFocusedWindowID = nil
    guard !isFloatingOverride(windowID) else { return }
    guard let layoutID = layoutID(of: windowID) else {
      pendingFocusedWindowID = windowID
      return
    }
    layouts[layoutID]?.focusedWindowID = windowID
  }

  /// Handles a window moving or resizing outside tiling. Tiled windows go back to their tiles.
  package mutating func windowFrameDidChange(
    _ windowID: CGWindowID,
    effects: inout [TilingEffect]
  ) {
    guard !isFloatingOverride(windowID) else { return }
    if let id = layoutID(of: windowID), dwindleAttempts[id]?.verified == true {
      dwindleAttempts.removeValue(forKey: id)
    }
    effects.append(.scheduleReconcile)
  }

  /// The windows whose Space membership differs from the last reconcile, or `nil` when no
  /// window's did and the topology is known.
  package func membershipChanges(_ membership: [CGWindowID: Set<UInt64>]) -> Set<CGWindowID>? {
    let previous = topology?.spaceIDsByWindowID ?? [:]
    guard topology == nil || membership != previous else { return nil }
    return Set(membership.keys).union(previous.keys).filter { membership[$0] != previous[$0] }
  }

  /// Counts down to the next retry of windows whose Accessibility facts were unavailable, and
  /// returns them when it is due. The wait doubles after each retry.
  package mutating func dueFactRetryWindowIDs() -> Set<CGWindowID> {
    let unavailableIDs = unavailableFactWindowIDs
    guard !unavailableIDs.isEmpty else { return [] }
    factRetry.countdown -= 1
    guard factRetry.countdown <= 0 else { return [] }

    factRetry.interval = min(factRetry.interval * 2, FactRetryState.maximumInterval)
    factRetry.countdown = factRetry.interval
    return unavailableIDs
  }

  private func initialState(
    for layoutID: TilingLayoutID,
    previousLayoutsByID: [TilingLayoutID: TilingLayoutState]
  ) -> TilingLayoutState {
    var state =
      previousLayoutsByID
      .filter { $0.key.spaceID == layoutID.spaceID }
      .min { $0.key.displayID < $1.key.displayID }?
      .value ?? defaults
    state.tree = nil
    state.omittedWindowIDs = []
    state.focusedWindowID = nil
    return state
  }
}
