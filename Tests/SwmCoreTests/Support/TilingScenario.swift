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

  /// How rule placements turn out. Placements apply by default.
  var placement: (WindowRulePlacement, CGWindowID) -> WindowRulePlacementResult = { _, _ in
    .applied
  }

  private var depth = 0

  /// Applies an input, answering snapshot and placement effects as `Tiling` does. ``effects``
  /// collects every effect of the call, including those of the answers.
  @discardableResult
  mutating func send(_ input: TilingInput) -> TilingResult {
    if depth == 0 { effects = [] }
    depth += 1
    defer { depth -= 1 }
    let update = model.update(input)
    effects += update.effects
    for effect in update.effects { answer(effect) }
    return update.result
  }

  @discardableResult
  mutating func send(_ command: TilingCommand) -> TilingResult {
    send(.command(command))
  }

  /// Calls a model method, answering its effects as ``send(_:)-(TilingInput)`` does.
  @discardableResult
  mutating func update<Result>(_ body: (inout TilingModel, inout [TilingEffect]) -> Result)
    -> Result
  {
    effects = []
    var newEffects = [TilingEffect]()
    let result = body(&model, &newEffects)
    effects = newEffects
    depth += 1
    defer { depth -= 1 }
    for effect in newEffects { answer(effect) }
    return result
  }

  mutating func reconcile() {
    send(.reconcile(reflow: false))
  }

  /// Reconciles, then reflows the visible Spaces, as `Tiling.initialize()` does.
  mutating func reconcileAndReflow() {
    send(.reconcile(reflow: true))
  }

  /// Records an issue when the window is not in exactly one layout.
  mutating func setWindowLayout(
    _ selection: WindowLayoutSelection,
    for windowID: CGWindowID,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    if send(.setWindowLayout(selection, windowID)) == .ignored {
      Issue.record(
        "window \(windowID) is not in exactly one layout", sourceLocation: sourceLocation)
    }
  }

  mutating func setLayout(_ selection: LayoutSelection, for spaceID: UInt64) {
    send(.setLayout(selection, spaceID: spaceID))
  }

  mutating func addRule(_ arguments: [String]) throws {
    send(.setRules(model.rules + [try WindowRule.parse(arguments: arguments)]))
  }

  mutating func removeRule(labeled label: String) {
    send(.setRules(model.rules.filter { $0.label != label }))
  }

  /// The frames a layout would place its windows in, leaving the model unchanged.
  func plan(_ spaceID: UInt64, display: String = "display") -> [CGWindowID: CGRect]? {
    var model = model
    return model.layoutPlan(for: TilingLayoutID(spaceID: spaceID, displayID: display))
  }

  var snapshot: TilingSnapshot {
    TilingSnapshot(
      windows: windows,
      topology: topology,
      placementContext: RulePlacementContext(
        spaceIDs: [10, 11], displayIDs: displays.keys.sorted())
    )
  }

  private mutating func answer(_ effect: TilingEffect) {
    switch effect {
    case .readSnapshot:
      send(.snapshot(snapshot))
    case .placeWindow(let placement, let windowID, _, _):
      send(.placementFinished(placement, windowID, self.placement(placement, windowID)))
    default:
      break
    }
  }
}
