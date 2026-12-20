import CoreGraphics

/// Work the tiling model asks the platform to do, in order.
package enum TilingEffect: Equatable {
  /// Moves windows to frames, animating when animation is on.
  case applyFrames([CGWindowID: CGRect])

  /// Moves a dwindle layout's windows and reports back which ones reached their frames.
  case applyDwindleFrames(TilingLayoutID, attempt: Int, [CGWindowID: CGRect])

  case cancelAnimations(Set<CGWindowID>)

  case cancelAllAnimations

  /// Stops animating windows that closed or left their layouts.
  case retainAnimatedWindows(Set<CGWindowID>)

  /// Settles a window's pending frame writes before something moves it directly.
  case prepareForSynchronousMutation(CGWindowID)

  /// Applies a rule's grid or display placement, then reports the result to
  /// `TilingModel.finishRulePlacement(_:for:result:)`.
  case placeWindow(
    WindowRulePlacement,
    CGWindowID,
    destination: TilingLayoutID,
    settings: SpaceSettings
  )

  /// Moves a window to the Space at a one-based index, then reconciles.
  case moveToSpace(CGWindowID, index: Int)

  /// Reads the windows and Spaces and answers with a `.snapshot` input. `ruleTargets` asks for
  /// the Space and display lists that rules with those targets read.
  case readSnapshot(ruleTargets: Bool)

  /// A reconcile finished against a snapshot of these windows.
  case reconciled(liveWindowIDs: Set<CGWindowID>)

  /// Reconciles and reflows on the next run-loop turn, coalescing repeated requests.
  case scheduleReconcile

  case log(String, level: LogLevel)
}
