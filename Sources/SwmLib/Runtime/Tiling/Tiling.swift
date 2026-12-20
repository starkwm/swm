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

  var model: TilingModel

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
  var scheduledReconcile: Task<Void, Never>?
  var ruleSpaceMoveTasks = [CGWindowID: Task<Void, Never>]()
  var membershipPollingTask: Task<Void, Never>?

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
      self?.recordRefusedFrame(for: id, target: target, actual: actual)
    }
    if let windows {
      frameReconciler?.onInteractionEnded = { [weak self] in
        guard let self else { return }
        self.retryDwindle(Array(self.model.layouts.keys))
        self.reconcileAndReflowVisibleSpaces()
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
    membershipPollingTask?.cancel()
    scheduledReconcile?.cancel()
    for task in ruleSpaceMoveTasks.values { task.cancel() }
  }

  var rules: [WindowRule] { model.rules }

  var defaultState: TilingLayoutState { model.defaults }

  func activeSpaceDidChange(to spaceID: UInt64) {
    model.activeSpace.update(to: spaceID)
  }

  func activeSpaceBecameUnavailable() {
    model.activeSpace.invalidate()
  }

  /// The active Space, read from the window server when no Space event has reported it.
  func resolveActiveSpaceID() -> UInt64? {
    if let id = model.activeSpace.current { return id }
    guard let id = spaces.activeSpaceProvider() else { return nil }

    model.activeSpace.update(to: id)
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
    return update {
      $0.restoreLayoutSettings(
        defaults: snapshot.defaults,
        byLayoutID: snapshot.byLayoutID,
        effects: &$1
      )
    }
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
    update { $0.cancelAllAnimations(effects: &$1) }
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

  /// Changes the model, then runs the effects the change asked for.
  @discardableResult
  func update<Result>(_ body: (inout TilingModel, inout [TilingEffect]) -> Result) -> Result {
    var effects = [TilingEffect]()
    let result = body(&model, &effects)
    run(effects)
    updateMembershipPolling()
    return result
  }

  /// Performs the model's effects against the platform, in order.
  func run(_ effects: [TilingEffect]) {
    for effect in effects {
      switch effect {
      case .applyFrames(let frames):
        frameReconciler?.apply(frames)
      case .applyDwindleFrames(let id, let attempt, let frames):
        frameReconciler?.apply(frames) { [weak self] results in
          self?.update {
            $0.dwindleFramesDelivered(id, attempt: attempt, results: results, effects: &$1)
          }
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
        model.finishRulePlacement(placement, for: windowID, result: result)
      case .moveToSpace(let windowID, let index):
        startRuleSpaceMove(windowID, to: index)
      case .reconcile:
        reconcile()
      case .scheduleReconcile:
        scheduleReconcileAndReflow()
      case .log(let message, let level):
        log(message, level: level)
      }
    }
  }
}

struct TilingReconciliationSnapshot {
  let windows: [TilingWindowSnapshot]

  let topology: SpaceTopology?
}
