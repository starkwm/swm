import CoreGraphics
import SwmCore

@MainActor
public final class Tiling {
  private(set) var model: TilingModel

  let platform: Platform
  var timers = [TilingTimer: Task<Void, Never>]()
  var ruleSpaceMoveTasks = [CGWindowID: Task<Void, Never>]()

  var frameReconciler: WindowFrameReconciler? { platform.frames }

  public init(platform: Platform) {
    self.platform = platform
    model = TilingModel(activeSpaceID: platform.spaces.activeSpaceID())
    platform.frames?.onFrameRefused = { [weak self] id, target, actual in
      self?.send(.frameRefused(id, target: target, actual: actual))
    }
    platform.frames?.onInteractionEnded = { [weak self] in
      self?.send(.interactionEnded)
    }
  }

  deinit {
    for timer in timers.values { timer.cancel() }
    for task in ruleSpaceMoveTasks.values { task.cancel() }
  }

  var rules: [WindowRule] { model.rules }

  var defaultState: TilingLayoutState { model.defaults }

  func activeSpaceDidChange(to spaceID: UInt64) {
    send(.activeSpaceChanged(spaceID))
  }

  func activeSpaceBecameUnavailable() {
    send(.activeSpaceUnavailable)
  }

  /// The active Space, read from the window server when no Space event has reported it.
  func resolveActiveSpaceID() -> UInt64? {
    if let id = model.activeSpace.current { return id }
    guard let id = platform.spaces.activeSpaceID() else { return nil }

    send(.activeSpaceChanged(id))
    return id
  }

  public func initialize() {
    reconcileAndReflowVisibleSpaces()
  }

  var animationDuration: Double { frameReconciler?.animationDuration ?? 0 }

  var animationEasing: AnimationEasing { frameReconciler?.animationEasing ?? .easeOutQuad }

  func setAnimationDuration(_ duration: Double) {
    frameReconciler?.animationDuration = duration
  }

  func setAnimationEasing(_ easing: AnimationEasing) {
    frameReconciler?.animationEasing = easing
  }

  func settingsSnapshot() -> TilingSettingsSnapshot {
    TilingSettingsSnapshot(
      animationDuration: animationDuration,
      animationEasing: animationEasing,
      defaults: model.defaults.settings,
      byLayoutID: model.layouts.mapValues(\.settings)
    )
  }

  @discardableResult
  func restoreSettings(_ snapshot: TilingSettingsSnapshot) -> Bool {
    setAnimationDuration(snapshot.animationDuration)
    setAnimationEasing(snapshot.animationEasing)
    return send(
      .restoreLayoutSettings(defaults: snapshot.defaults, byLayoutID: snapshot.byLayoutID)
    ) == .done
  }

  func destinationFrame(for windowID: CGWindowID) -> CGRect? {
    frameReconciler?.frames(for: [windowID])[windowID]
  }

  func animateFrame(_ frame: CGRect, for windowID: CGWindowID) -> Bool {
    guard frameReconciler?.animationEnabled == true else { return false }
    run([.applyFrames([windowID: frame])])
    return true
  }

  func cancelAnimation(for windowID: CGWindowID) {
    run([.cancelAnimations([windowID])])
  }

  func isInteractingWithWindow(_ windowID: CGWindowID) -> Bool {
    frameReconciler?.isInteracting(windowID) == true
  }

  func prepareForSynchronousMutation(for windowID: CGWindowID) {
    run([.prepareForSynchronousMutation(windowID)])
  }

  func cancelAnimations() {
    send(.cancelAnimations)
  }

  func layoutState(for spaceID: UInt64) -> TilingLayoutState? {
    model.layoutState(for: spaceID)
  }

  func isWindowTiled(_ windowID: CGWindowID) -> Bool {
    model.isWindowTiled(windowID)
  }

  /// How the last reconcile treated a window, or `nil` when it was not part of it.
  func tilingStatus(for windowID: CGWindowID) -> WindowDisposition? {
    model.tilingStatus(for: windowID)
  }

  func layoutIDs(for spaceID: UInt64) -> [TilingLayoutID] {
    model.layoutIDs(for: spaceID)
  }

  func layoutPlan(for layoutID: TilingLayoutID) -> [CGWindowID: CGRect]? {
    var model = model
    return model.layoutPlan(for: layoutID)
  }

  func masterWindowID(inLayoutContaining windowID: CGWindowID) -> CGWindowID? {
    model.masterWindowID(inLayoutContaining: windowID)
  }

  func cycledWindowID(
    from windowID: CGWindowID?,
    in direction: CycleDirection,
    fallbackSpaceID: UInt64? = nil
  ) -> CGWindowID? {
    model.cycledWindowID(from: windowID, in: direction, fallbackSpaceID: fallbackSpaceID)
  }

  /// Applies a command, runs its effects, and returns what it did.
  @discardableResult
  func send(_ command: TilingCommand) -> TilingResult {
    var command = command
    if case .swapWindow(let windowID, let direction, _) = command,
      let candidates = model.floatingSwapCandidates(for: windowID)
    {
      let frames = frameReconciler?.frames(for: candidates) ?? [:]
      command = .swapWindow(windowID, direction, floatingFrames: frames)
    }
    return send(.command(command))
  }

  /// Applies an input to the model, then runs the effects it asked for.
  @discardableResult
  func send(_ input: TilingInput) -> TilingResult {
    let update = model.update(input)
    run(update.effects)
    return update.result
  }

  /// Performs the model's effects against the platform, in order.
  func run(_ effects: [TilingEffect]) {
    for effect in effects {
      switch effect {
      case .applyFrames(let frames):
        frameReconciler?.apply(frames)
      case .applyDwindleFrames(let id, let attempt, let frames):
        frameReconciler?.apply(frames) { [weak self] results in
          self?.send(.dwindleFramesDelivered(id, attempt: attempt, results: results))
        }
      case .cancelAnimations(let windowIDs):
        frameReconciler?.cancelAnimations(for: windowIDs)
      case .cancelAllAnimations:
        frameReconciler?.cancelAnimations()
      case .retainAnimatedWindows(let windowIDs):
        frameReconciler?.retainWindows(windowIDs)
      case .prepareForSynchronousMutation(let windowID):
        frameReconciler?.prepareForSynchronousMutation(for: windowID)
      case .placeWindow(let placement, let windowID, let destination, let settings):
        let result = platform.windows.place(
          placement, windowID: windowID, destination: destination, settings: settings)
        send(.placementFinished(placement, windowID, result))
      case .moveToSpace(let windowID, let index):
        startRuleSpaceMove(windowID, to: index)
      case .readSnapshot(let ruleTargets):
        send(.snapshot(readSnapshot(ruleTargets: ruleTargets)))
      case .reconciled(let liveWindowIDs):
        assert(
          invariantViolations(liveWindowIDs: liveWindowIDs).isEmpty,
          "tiling invariants violated: \(invariantViolations(liveWindowIDs: liveWindowIDs))"
        )
      case .schedule(let timer, let delay):
        // A nested input run by an earlier effect may already have cancelled this timer.
        guard model.scheduledTimers.contains(timer) else { continue }
        schedule(timer, after: delay)
      case .cancel(let timer):
        timers.removeValue(forKey: timer)?.cancel()
      case .readMembership:
        send(.membershipRead(platform.windows.spaceMembership()))
      case .readFacts(let windowIDs):
        send(
          .factsRead(
            stillUnavailable: platform.windows.windowsWithUnavailableFacts(in: windowIDs),
            checked: windowIDs
          )
        )
      case .logWindow(let message, let windowID):
        if let description = platform.windows.description(of: windowID) {
          log("\(message) \(description)")
        } else {
          log("\(message) id: \(windowID)")
        }
      case .log(let message, let level):
        log(message, level: level)
      }
    }
  }

  private func readSnapshot(ruleTargets: RuleTargets) -> TilingSnapshot {
    let snapshot = platform.windows.tilingSnapshot()
    return TilingSnapshot(
      windows: snapshot.windows,
      topology: snapshot.topology,
      placementContext: RulePlacementContext(
        interactingWindowIDs: Set(snapshot.windows.map(\.id).filter(isInteractingWithWindow)),
        spaceIDs: ruleTargets.contains(.spaces) ? platform.spaces.allSpaceIDs() : [],
        displayIDs: ruleTargets.contains(.displays) ? platform.spaces.displayIDs() : []
      )
    )
  }
}

struct TilingReconciliationSnapshot {
  let windows: [TilingWindowSnapshot]

  let topology: SpaceTopology?
}
