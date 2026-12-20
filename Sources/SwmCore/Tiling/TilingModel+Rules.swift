import CoreGraphics

/// Platform facts rule placement reads.
package struct RulePlacementContext {
  /// Windows the user is dragging or resizing, which rules leave alone.
  package var interactingWindowIDs = Set<CGWindowID>()

  /// Windows already moving to a rule's Space.
  package var movingWindowIDs = Set<CGWindowID>()

  /// Every Space, in Mission Control order, for rules that target a Space by index.
  package var spaceIDs = [UInt64]()

  /// Every display, for rules that target a display.
  package var displayIDs = [String]()

  package init(
    interactingWindowIDs: Set<CGWindowID> = [],
    movingWindowIDs: Set<CGWindowID> = [],
    spaceIDs: [UInt64] = [],
    displayIDs: [String] = []
  ) {
    self.interactingWindowIDs = interactingWindowIDs
    self.movingWindowIDs = movingWindowIDs
    self.spaceIDs = spaceIDs
    self.displayIDs = displayIDs
  }
}

extension TilingModel {
  /// Whether a window's title change alters what the rules ask of it.
  package func titleChangeAltersRules(for identity: some WindowRuleSubject, windowID: CGWindowID)
    -> Bool
  {
    rules.contains(where: \.filtersTitle)
      && WindowRuleActions.resolve(rules, for: identity) != windows[windowID]?.ruleActions
  }

  /// Asks to apply the parts of each window's rule placement that have not been applied yet.
  ///
  /// A grid or display placement becomes a `.placeWindow` effect whose result comes back through
  /// ``finishRulePlacement(_:for:result:)``. A Space placement becomes a `.moveToSpace` effect.
  package mutating func applyRulePlacements(
    _ actions: [CGWindowID: WindowRuleActions],
    windows snapshots: [TilingWindowSnapshot],
    topology: SpaceTopology,
    context: RulePlacementContext,
    effects: inout [TilingEffect]
  ) {
    for windowID in windows.keys where actions[windowID] == nil {
      windows[windowID]?.appliedPlacement = nil
    }
    for window in snapshots.sorted(by: { $0.id < $1.id }) {
      let desired = actions[window.id]?.placement ?? WindowRulePlacement()
      if desired.isEmpty {
        windows[window.id]?.appliedPlacement = nil
        continue
      }
      var applied = windows[window.id]?.appliedPlacement ?? WindowRulePlacement()
      if desired.grid == nil { applied.grid = nil }
      if desired.display == nil { applied.display = nil }
      if desired.space == nil { applied.space = nil }
      defer { windows[window.id, default: WindowRecord()].appliedPlacement = applied }
      guard !context.movingWindowIDs.contains(window.id) else { continue }
      var placement = WindowRulePlacement(
        grid: desired.grid != applied.grid ? desired.grid : nil,
        display: desired.display != applied.display ? desired.display : nil,
        space: desired.space != applied.space ? desired.space : nil
      )
      if placement.display != nil { placement.grid = desired.grid }
      guard !placement.isEmpty else { continue }
      guard !context.interactingWindowIDs.contains(window.id),
        !window.isMinimized, window.isMovable, window.subrole == "AXStandardWindow",
        let layoutID = topology.layoutID(for: window.id, on: window.displayID),
        topology.visibleLayoutIDs.contains(layoutID)
      else { continue }
      if let space = placement.space {
        guard let spaceID = context.spaceIDs.element(atOneBasedIndex: space),
          topology.spacesByID[spaceID]?.type == .normal
        else { continue }
        applied.space = space
        if spaceID != layoutID.spaceID {
          applied.grid = nil
          effects.append(.prepareForSynchronousMutation(window.id))
          effects.append(.moveToSpace(window.id, index: space))
          continue
        }
        placement.space = nil
        guard !placement.isEmpty else { continue }
      }
      let destinationLayoutID: TilingLayoutID
      if let display = placement.display {
        guard let displayID = display.resolve(in: context.displayIDs),
          let target = topology.visibleLayoutIDs.first(where: { $0.displayID == displayID })
        else { continue }
        destinationLayoutID = target
      } else {
        destinationLayoutID = layoutID
      }
      let selection = layouts[destinationLayoutID]?.selection ?? defaults.selection
      if !window.isResizable || (selection != .float && !isFloatingOverride(window.id)) {
        placement.grid = nil
      }
      guard !placement.isEmpty else { continue }
      effects.append(.prepareForSynchronousMutation(window.id))
      effects.append(
        .placeWindow(
          placement,
          window.id,
          destination: destinationLayoutID,
          settings: spaceSettings.settings(for: destinationLayoutID.spaceID)
        )
      )
    }
  }

  /// Records the result of a `.placeWindow` effect. A placement that ran, even one that failed,
  /// is not retried, and its window's layout is read again.
  package mutating func finishRulePlacement(
    _ placement: WindowRulePlacement,
    for windowID: CGWindowID,
    result: WindowRulePlacementResult
  ) {
    guard result != .deferred else { return }
    windows[windowID, default: WindowRecord()].ruleMoved = true
    if let display = placement.display {
      windows[windowID]?.appliedPlacement?.display = display
      windows[windowID]?.appliedPlacement?.grid = nil
    }
    if let grid = placement.grid { windows[windowID]?.appliedPlacement?.grid = grid }
  }

  /// The windows rule placements moved since the last call.
  package mutating func takeRuleMovedWindowIDs() -> Set<CGWindowID> {
    let windowIDs = Set(windows.filter(\.value.ruleMoved).keys)
    for windowID in windowIDs { windows[windowID]?.ruleMoved = false }
    return windowIDs
  }
}
