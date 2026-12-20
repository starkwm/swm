import CoreGraphics

/// Work the tiling model asks the platform to do, in order.
package enum TilingEffect: Equatable {
  /// Moves windows to frames, animating when animation is on.
  case applyFrames([CGWindowID: CGRect])

  /// Moves a dwindle layout's windows and reports back which ones reached their frames.
  case applyDwindleFrames(TilingLayoutID, attempt: Int, [CGWindowID: CGRect])

  case cancelAnimations(Set<CGWindowID>)

  case cancelAllAnimations

  /// Reads the windows and Spaces again and reconciles before the next effect.
  case reconcile

  /// Reconciles and reflows on the next run-loop turn, coalescing repeated requests.
  case scheduleReconcile

  case log(String, level: LogLevel)
}
