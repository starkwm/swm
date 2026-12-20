import CoreGraphics
import Testing

@testable import SwmCore

/// Drives a ``TilingModel`` through reconciles as `Tiling` does, against windows and Spaces the
/// test changes between calls. Rule placements do not run.
struct TilingScenario {
  var model = TilingModel()

  var windows: [TilingWindowSnapshot]

  /// The Spaces of each window. `nil` puts every window on Space 10.
  var memberships: [CGWindowID: Set<UInt64>]?

  var visibleSpaceID: UInt64 = 10

  /// The normal Spaces. Space 12 is always a fullscreen Space.
  var normalSpaceIDs: Set<UInt64> = [10, 11]

  /// The display the window server reports Spaces 10 and 11 on.
  var spaceDisplayID = "display"

  var displays = ["display": displayFrame]

  /// The effects of the last call.
  private(set) var effects = [TilingEffect]()

  init(_ windows: [TilingWindowSnapshot], memberships: [CGWindowID: Set<UInt64>]? = nil) {
    self.windows = windows
    self.memberships = memberships
  }

  /// Displays `display-a` and `display-b` side by side, sharing Spaces 10 and 11.
  static func sharedSpaces(_ windows: [TilingWindowSnapshot]) -> TilingScenario {
    var scenario = TilingScenario(windows)
    scenario.spaceDisplayID = "Main"
    scenario.displays = [
      "display-a": CGRect(x: 0, y: 0, width: 1_000, height: 800),
      "display-b": CGRect(x: 1_000, y: 0, width: 800, height: 800),
    ]
    return scenario
  }

  var topology: SpaceTopology {
    SpaceTopology(
      spacesByID: Dictionary(
        uniqueKeysWithValues: normalSpaceIDs.map {
          ($0, SpaceTopologyDescriptor(id: $0, displayID: spaceDisplayID, type: .normal))
        }
      ).merging([12: SpaceTopologyDescriptor(id: 12, displayID: spaceDisplayID, type: .fullscreen)])
      { current, _ in current },
      visibleSpaceIDByDisplayID: [spaceDisplayID: visibleSpaceID],
      spaceIDsByWindowID: memberships
        ?? Dictionary(uniqueKeysWithValues: windows.map { ($0.id, Set([UInt64(10)])) }),
      displaysByID: displays.mapValues { SpaceTopologyDisplay(visibleFrame: $0) }
    )
  }

  /// Reconciles, as `Tiling.reconcile()` does.
  mutating func reconcile() {
    effects = []
    reconcileOnly()
  }

  /// Reconciles, then reflows the visible Spaces, as `Tiling.initialize()` does.
  mutating func reconcileAndReflow() {
    reconcile()
    model.reflowVisibleSpaces(effects: &effects)
  }

  /// Runs a model change, reconciling where its effects ask to.
  @discardableResult
  mutating func update<Result>(_ body: (inout TilingModel, inout [TilingEffect]) -> Result)
    -> Result
  {
    var effects = [TilingEffect]()
    let result = body(&model, &effects)
    self.effects = effects
    if effects.contains(.reconcile) { reconcileOnly() }
    return result
  }

  /// Floats or tiles a window, then reconciles and reflows as `Tiling.setWindowLayout` does.
  /// Records an issue when the window is not in exactly one layout.
  mutating func setWindowLayout(
    _ selection: WindowLayoutSelection,
    for windowID: CGWindowID,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    var effects = [TilingEffect]()
    guard let layoutID = model.setWindowLayout(selection, for: windowID, effects: &effects) else {
      Issue.record(
        "window \(windowID) is not in exactly one layout", sourceLocation: sourceLocation)
      return
    }
    self.effects = effects
    reconcileOnly()
    let layoutIDs = Set([layoutID, model.layoutID(of: windowID)].compactMap { $0 })
    model.applyPlans(for: layoutIDs.sorted(), effects: &self.effects)
  }

  mutating func setLayout(_ selection: LayoutSelection, for spaceID: UInt64) {
    update { $0.setLayout(selection, for: spaceID, effects: &$1) }
  }

  mutating func addRule(_ arguments: [String]) throws {
    model.rules.append(try WindowRule.parse(arguments: arguments))
    reconcileAndReflow()
  }

  mutating func removeRule(labeled label: String) {
    model.rules.removeAll { $0.label == label }
    reconcileAndReflow()
  }

  /// The frames a layout would place its windows in, leaving the model unchanged.
  func plan(_ spaceID: UInt64, display: String = "display") -> [CGWindowID: CGRect]? {
    var model = model
    return model.layoutPlan(for: TilingLayoutID(spaceID: spaceID, displayID: display))
  }

  private mutating func reconcileOnly() {
    let topology = topology
    let start = model.beginReconcile(windows: windows, topology: topology)
    var effects = [TilingEffect]()
    model.reconcile(
      start,
      windows: windows,
      topology: topology,
      placedWindowIDs: [],
      movingWindowIDs: [],
      effects: &effects
    )
    self.effects += effects
  }
}
