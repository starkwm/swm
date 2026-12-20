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
  case readSnapshot(ruleTargets: RuleTargets)

  /// A reconcile finished against a snapshot of these windows.
  case reconciled(liveWindowIDs: Set<CGWindowID>)

  /// Fires `.timerFired(timer)` after `delay`, replacing a pending firing of the same timer.
  case schedule(TilingTimer, after: Duration)

  /// Drops a pending firing of a timer.
  case cancel(TilingTimer)

  /// Reads which Spaces hold each window and answers with a `.membershipRead` input.
  case readMembership

  /// Checks whether these windows still lack Accessibility facts and answers with `.factsRead`.
  case readFacts(Set<CGWindowID>)

  /// Logs a message about a window, described as fully as the platform can.
  case logWindow(String, CGWindowID)

  case log(String, level: LogLevel)
}

/// The lists a reconcile snapshot must include for rules that place windows by Space or display.
package struct RuleTargets: OptionSet, Hashable, Sendable {
  package let rawValue: Int

  package init(rawValue: Int) {
    self.rawValue = rawValue
  }

  package static let spaces = RuleTargets(rawValue: 1 << 0)
  package static let displays = RuleTargets(rawValue: 1 << 1)
}
