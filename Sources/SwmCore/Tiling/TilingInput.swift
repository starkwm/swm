import CoreGraphics

/// A change the user or configuration asks tiling to make.
package enum TilingCommand: Equatable {
  /// Sets the layout of one Space, or of every Space and future Spaces when `spaceID` is `nil`.
  case setLayout(LayoutSelection, spaceID: UInt64?)
  case changeMasterRatio(LayoutRatioChange, spaceID: UInt64?)
  case setMasterPlacement(MasterPlacement, spaceID: UInt64?)
  case cycleMasterPlacement(CycleDirection, spaceID: UInt64)
  case changeSplitRatio(LayoutRatioChange, spaceID: UInt64?)
  case setSplitDirectionPreservation(Bool, spaceID: UInt64?)
  case restoreLayoutSettings(
    defaults: TilingLayoutSettings,
    byLayoutID: [TilingLayoutID: TilingLayoutSettings]
  )

  /// Reflows one Space, or the visible Spaces when `spaceID` is `nil`.
  case reflow(spaceID: UInt64?)

  /// Swaps a window with its neighbour. `floatingFrames` holds the current frames of a floating
  /// window's swap candidates, from ``TilingModel/floatingSwapCandidates(for:)``.
  case swapWindow(CGWindowID, CardinalDirection, floatingFrames: [CGWindowID: CGRect] = [:])
  case swapWindowInOrder(CGWindowID, CycleDirection)
  case swapWindowWithMaster(CGWindowID)
  case setWindowLayout(WindowLayoutSelection, CGWindowID)
  case changeDwindleSplitRatio(LayoutRatioChange, CGWindowID)
  case toggleDwindleSplit(CGWindowID)
  case swapDwindleSplit(CGWindowID)

  /// Sets the gap of one Space, or of every Space and the defaults when `spaceID` is `nil`.
  case setGap(Int, spaceID: UInt64?)

  /// Sets the `sides` of the padding of one Space, or of every Space and the defaults.
  case setPadding(SpacePadding, sides: Set<PaddingSide>, spaceID: UInt64?)

  /// Restores gap and padding settings saved before a config reload.
  case restoreSpaceSettings(SpaceSettingsSnapshot)

  case setRules([WindowRule])

  /// Reads the windows and Spaces again, then reflows the visible Spaces when `reflow` is set.
  case reconcile(reflow: Bool)

  case cancelAnimations
}

/// Something tiling reacts to: a command, an event, or the answer to an effect.
package enum TilingInput: Equatable {
  case command(TilingCommand)

  /// The answer to a `.readSnapshot` effect.
  case snapshot(TilingSnapshot)

  /// The result of a `.placeWindow` effect.
  case placementFinished(WindowRulePlacement, CGWindowID, WindowRulePlacementResult)

  /// The windows of a `.applyDwindleFrames` effect reported whether they reached their frames.
  case dwindleFramesDelivered(TilingLayoutID, attempt: Int, results: [CGWindowID: Bool])

  /// A window kept a larger size than the frame tiling gave it.
  case frameRefused(CGWindowID, target: CGRect, actual: CGRect)

  /// The user stopped dragging or resizing windows.
  case interactionEnded

  case windowFocused(CGWindowID)

  /// A window moved or resized, other than by tiling's own writes.
  case windowFrameChanged(CGWindowID)

  case windowTitleChanged(CGWindowID, WindowRuleIdentity)

  /// A `.moveToSpace` effect finished, whether or not the window moved.
  case spaceMoveFinished(CGWindowID)

  case timerFired(TilingTimer)

  /// The answer to a `.readMembership` effect: the Spaces that hold each window.
  case membershipRead([CGWindowID: Set<UInt64>])

  /// The answer to a `.readFacts` effect: the `checked` windows that still lack facts.
  case factsRead(stillUnavailable: Set<CGWindowID>, checked: Set<CGWindowID>)

  case activeSpaceChanged(UInt64)

  case activeSpaceUnavailable
}

/// A delay the model waits on. The shell owns the clock and reports firings as inputs.
package enum TilingTimer: Hashable {
  /// Coalesces reconcile requests from window events into one on the next run-loop turn.
  case reconcile

  /// Polls Space membership while an automatic layout is in use, since macOS sends no event
  /// when a window moves between Spaces.
  case membershipPoll
}

/// What a command did.
package enum TilingResult: Equatable {
  case done

  /// The command changed nothing, such as a layout command for a Space with no layout.
  case ignored

  case masterPlacement(MasterPlacement)

  case splitRatio(CGFloat)
}

/// The windows and Spaces a reconcile fits the layouts to, with the facts rule placement reads.
package struct TilingSnapshot: Equatable {
  package var windows: [TilingWindowSnapshot]

  /// The Spaces and displays, or `nil` while the window server cannot report them.
  package var topology: SpaceTopology?

  package var placementContext: RulePlacementContext

  package init(
    windows: [TilingWindowSnapshot],
    topology: SpaceTopology?,
    placementContext: RulePlacementContext = RulePlacementContext()
  ) {
    self.windows = windows
    self.topology = topology
    self.placementContext = placementContext
  }
}

/// What to do once a reconcile finishes.
package enum ReconcileFollowUp: Equatable {
  case reflowVisibleSpaces

  /// Reflows the layout a window left and the one it joined.
  case reflowLayouts(of: CGWindowID, from: TilingLayoutID)
}

/// A reconcile waiting for a snapshot or for rule placements.
package struct PendingReconcile: Equatable {
  package enum Stage: Equatable {
    case awaitingSnapshot

    /// Rule placements are running against `snapshot`.
    case placing(ReconcileStart, snapshot: TilingSnapshot, remaining: Int)

    /// Rule placements moved windows, so the reconcile needs a fresh snapshot.
    case awaitingRefresh(ReconcileStart)
  }

  package var stage = Stage.awaitingSnapshot

  package var followUps = [ReconcileFollowUp]()
}
