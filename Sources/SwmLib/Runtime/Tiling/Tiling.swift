import CoreGraphics
import SwmCore

@MainActor
public final class Tiling {
  typealias RulePlacementHandler = (
    WindowRulePlacement, CGWindowID, TilingLayoutID, SpaceSettings
  ) -> WindowRulePlacementResult
  typealias RuleSpaceMoveHandler = (CGWindowID, Int) async throws -> Void
  typealias SnapshotProvider = () -> TilingReconciliationSnapshot
  typealias WindowSpaceMembershipProvider = () -> [CGWindowID: Set<UInt64>]
  typealias UnavailableFactsProvider = (Set<CGWindowID>) -> Set<CGWindowID>
  typealias RuleIdentityProvider = (CGWindowID) -> WindowRuleIdentity?

  private(set) var model: TilingModel

  let snapshot: SnapshotProvider
  let spaces: Spaces
  let windows: Windows?
  let frameReconciler: WindowFrameReconciler?
  let windowSpaceMembership: WindowSpaceMembershipProvider
  let unavailableFacts: UnavailableFactsProvider
  let ruleIdentity: RuleIdentityProvider
  let ruleDisplayIDs: () -> [String]
  let rulePlacement: RulePlacementHandler
  let ruleSpaceIDs: () -> [UInt64]
  let ruleSpaceMove: RuleSpaceMoveHandler
  var timers = [TilingTimer: Task<Void, Never>]()
  var ruleSpaceMoveTasks = [CGWindowID: Task<Void, Never>]()

  public convenience init(windows: Windows, spaces: Spaces) {
    self.init(
      snapshot: {
        let windowSnapshots = windows.allWindows().map { $0.tilingSnapshot() }
        return TilingReconciliationSnapshot(
          windows: windowSnapshots,
          topology: spaces.snapshotTopology(for: windowSnapshots.map(\.id))
        )
      },
      spaces: spaces,
      windows: windows,
      frameReconciler: WindowFrameReconciler(
        currentFrame: { windows.window(by: $0)?.frame() },
        delivery: AnimationFrameDelivery(windows: windows)
      ),
      windowSpaceMembership: {
        Dictionary(
          uniqueKeysWithValues: windows.allWindows().map { window in
            (window.id, Set(WindowServerClient.shared.spaceIDs(containing: window.id)))
          }
        )
      },
      unavailableFacts: { windowIDs in
        windowIDs.filter { windows.window(by: $0)?.hasUnavailableTilingFacts ?? false }
      },
      ruleIdentity: { windows.window(by: $0)?.ruleIdentity }
    )
  }

  init(
    snapshot: @escaping SnapshotProvider,
    spaces: Spaces,
    windows: Windows? = nil,
    frameReconciler: WindowFrameReconciler? = nil,
    windowSpaceMembership: WindowSpaceMembershipProvider? = nil,
    unavailableFacts: UnavailableFactsProvider? = nil,
    ruleIdentity: RuleIdentityProvider? = nil,
    rulePlacement: RulePlacementHandler? = nil,
    ruleDisplayIDs: @escaping () -> [String] = { WindowRulePlacementApplier.displayIDs() },
    ruleSpaceIDs: @escaping () -> [UInt64] = { WindowServerClient.shared.allSpaceIDs() },
    ruleSpaceMove: RuleSpaceMoveHandler? = nil
  ) {
    self.ruleDisplayIDs = ruleDisplayIDs
    self.ruleSpaceIDs = ruleSpaceIDs
    self.ruleSpaceMove =
      ruleSpaceMove ?? { windowID, index in
        guard let windows else { return }
        try await WindowRulePlacementApplier(windows: windows).move(windowID, toSpace: index)
      }
    self.rulePlacement =
      rulePlacement ?? { placement, windowID, destination, settings in
        guard let windows else { return .deferred }
        return WindowRulePlacementApplier(windows: windows)
          .apply(placement, to: windowID, destination: destination, settings: settings)
      }
    self.snapshot = snapshot
    self.spaces = spaces
    model = TilingModel(activeSpaceID: spaces.initialActiveSpaceID)
    self.windows = windows
    self.frameReconciler = frameReconciler
    self.windowSpaceMembership =
      windowSpaceMembership ?? { snapshot().topology?.spaceIDsByWindowID ?? [:] }
    self.unavailableFacts =
      unavailableFacts ?? { windowIDs in
        Set(
          snapshot().windows.filter { windowIDs.contains($0.id) && $0.hasUnavailableFacts }
            .map(\.id)
        )
      }
    self.ruleIdentity =
      ruleIdentity ?? { windowID in
        snapshot().windows.first { $0.id == windowID }.map {
          WindowRuleIdentity(app: $0.app, title: $0.title, bundleID: $0.bundleID)
        }
      }
    frameReconciler?.onFrameRefused = { [weak self] id, target, actual in
      self?.send(.frameRefused(id, target: target, actual: actual))
    }
    if let windows {
      frameReconciler?.onInteractionEnded = { [weak self] in
        self?.send(.interactionEnded)
      }
      frameReconciler?.monitorInteractions { point in
        guard let id = WindowServerClient.shared.frontmostWindowID(at: point),
          windows.window(by: id) != nil
        else { return nil }
        return id
      }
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
    guard let id = spaces.activeSpaceProvider() else { return nil }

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
    model.layoutPlan(for: layoutID)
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
        let result = rulePlacement(placement, windowID, destination, settings)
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
        schedule(timer, after: delay)
      case .cancel(let timer):
        timers.removeValue(forKey: timer)?.cancel()
      case .readMembership:
        send(.membershipRead(windowSpaceMembership()))
      case .readFacts(let windowIDs):
        send(.factsRead(stillUnavailable: unavailableFacts(windowIDs), checked: windowIDs))
      case .logWindow(let message, let windowID):
        if let window = windows?.window(by: windowID) {
          log("\(message) \(window)")
        } else {
          log("\(message) id: \(windowID)")
        }
      case .log(let message, let level):
        log(message, level: level)
      }
    }
  }

  private func readSnapshot(ruleTargets: Bool) -> TilingSnapshot {
    let snapshot = snapshot()
    return TilingSnapshot(
      windows: snapshot.windows,
      topology: snapshot.topology,
      placementContext: RulePlacementContext(
        interactingWindowIDs: Set(snapshot.windows.map(\.id).filter(isInteractingWithWindow)),
        spaceIDs: ruleTargets ? ruleSpaceIDs() : [],
        displayIDs: ruleTargets ? ruleDisplayIDs() : []
      )
    )
  }
}

struct TilingReconciliationSnapshot {
  let windows: [TilingWindowSnapshot]

  let topology: SpaceTopology?
}
