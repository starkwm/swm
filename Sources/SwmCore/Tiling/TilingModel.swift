import CoreGraphics

/// The state tiling decisions read and write.
package struct TilingModel: Equatable, Sendable {
  package var windows = [CGWindowID: WindowRecord]()

  package var layouts = [TilingLayoutID: TilingLayoutState]()

  package var dwindleAttempts = [TilingLayoutID: DwindleAttempt]()

  /// The number the next dwindle attempt takes, so a late result can tell it is stale.
  package var nextDwindleAttemptNumber = 0

  /// The settings new layouts start from.
  package var defaults = TilingLayoutState(
    selection: .float,
    masterRatio: 0.5,
    masterPlacement: .left,
    splitRatio: 0.5,
    preserveSplitDirections: false,
    omittedWindowIDs: []
  )

  package var rules = [WindowRule]()

  /// The Space topology of the last reconcile, or `nil` while it is unavailable.
  package var topology: SpaceTopology?

  /// Windows moving to a rule's Space. They stay out of their layouts until the move finishes.
  package var movingWindowIDs = Set<CGWindowID>()

  /// Timers waiting to fire.
  package var scheduledTimers = Set<TilingTimer>()

  /// A reconcile waiting for a snapshot or for rule placements.
  package var pendingReconcile: PendingReconcile?

  /// A window focused before reconcile placed it in a layout.
  package var pendingFocusedWindowID: CGWindowID?

  package var factRetry = FactRetryState()

  package var spaceSettings = SpaceSettingsStore()

  /// The active Space, and the one active before it.
  package var activeSpace: TrackedState<UInt64>

  package init(activeSpaceID: UInt64? = nil) {
    activeSpace = TrackedState(current: activeSpaceID)
  }

  package var floatingOverrideWindowIDs: Set<CGWindowID> {
    Set(windows.filter(\.value.floatingOverride).keys)
  }

  package var unavailableFactWindowIDs: Set<CGWindowID> {
    Set(windows.filter(\.value.factsUnavailable).keys)
  }

  package var minimumSizes: [CGWindowID: CGSize] {
    windows.compactMapValues(\.minimumSize)
  }

  package func layoutID(of windowID: CGWindowID) -> TilingLayoutID? {
    windows[windowID]?.layoutID
  }

  package func isFloatingOverride(_ windowID: CGWindowID) -> Bool {
    windows[windowID]?.floatingOverride == true
  }

  /// Sets `field` from `values` on every record, clearing it where `values` has no entry.
  package mutating func set<Value>(
    _ field: WritableKeyPath<WindowRecord, Value?>,
    to values: [CGWindowID: Value]
  ) {
    for windowID in windows.keys where values[windowID] == nil {
      windows[windowID]?[keyPath: field] = nil
    }
    for (windowID, value) in values {
      windows[windowID, default: WindowRecord()][keyPath: field] = value
    }
  }

  /// Turns `field` on for `windowIDs` and off for every other record.
  package mutating func set(
    _ field: WritableKeyPath<WindowRecord, Bool>, for windowIDs: Set<CGWindowID>
  ) {
    for windowID in windows.keys where !windowIDs.contains(windowID) {
      windows[windowID]?[keyPath: field] = false
    }
    for windowID in windowIDs {
      windows[windowID, default: WindowRecord()][keyPath: field] = true
    }
  }

  /// Drops the records of windows that are no longer live.
  package mutating func retainWindows(_ liveWindowIDs: Set<CGWindowID>) {
    windows = windows.filter { liveWindowIDs.contains($0.key) }
  }
}

/// Backs off rereading Accessibility facts that were unavailable.
package struct FactRetryState: Equatable {
  package static let maximumInterval = 16

  /// Membership polls to wait between retries, doubling up to ``maximumInterval``.
  package var interval = 1

  /// Membership polls left before the next retry.
  package var countdown = 1

  package init() {}
}
