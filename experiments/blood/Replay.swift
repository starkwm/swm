import CoreGraphics

private enum Action: UInt32 {
  case focus, cycle, swapOrder, swapMaster, swapDirection, select
  case masterRatio, splitRatio, preserve, placement, rotate, localRatio, toggle, swapSplit
}

private let modes: [LayoutSelection] = [.dwindle, .master, .monocle]
private let edges: [MasterPlacement] = [.left, .right, .top, .bottom]

private struct Step {
  let action: Action
  let id: UInt32
  let arg: UInt32
  let value: Double

  init(_ action: Action, _ id: UInt32 = 0, _ arg: UInt32 = 0, _ value: Double = 0) {
    self.action = action
    self.id = id
    self.arg = arg
    self.value = value
  }

  func apply(to model: inout TilingModel) -> UInt32 {
    var effects = [TilingEffect]()
    let direction: CycleDirection = arg == 0 ? .next : .prev
    let change: LayoutRatioChange = arg == 0 ? .absolute(value) : .relative(value)
    let done: Bool
    switch action {
    case .focus:
      model.windowDidFocus(id)
      done = model.layoutID(of: id) != nil
    case .cycle:
      return model.cycledWindowID(from: id == 0 ? nil : id, in: direction, fallbackSpaceID: 1) ?? 0
    case .swapOrder:
      done = model.swapWindowInOrder(id, in: direction, effects: &effects)
    case .swapMaster:
      done = model.swapWindowWithMaster(id, effects: &effects)
    case .swapDirection:
      done = model.swapWindow(id, in: directions[Int(arg)], floatingFrames: [:], effects: &effects)
    case .select:
      done = model.setLayout(modes[Int(arg)], for: 1, effects: &effects)
    case .masterRatio:
      done = model.changeMasterRatio(change, for: 1, effects: &effects)
    case .splitRatio:
      done = model.changeSplitRatio(change, for: 1, effects: &effects)
    case .preserve:
      done = model.setSplitDirectionPreservation(arg != 0, for: 1, effects: &effects)
    case .placement:
      done = model.setMasterPlacement(edges[Int(arg)], for: 1, effects: &effects)
    case .rotate:
      done = model.cycleMasterPlacement(direction, for: 1, effects: &effects) != nil
    case .localRatio:
      done = model.changeDwindleSplitRatio(change, for: id, effects: &effects) != nil
    case .toggle:
      done = model.toggleDwindleSplit(for: id, effects: &effects)
    case .swapSplit:
      done = model.swapDwindleSplit(for: id, effects: &effects)
    }
    return done ? 1 : 0
  }
}

private let sequence: [Step] = [
  .init(.focus, 1), .init(.cycle, 0), .init(.cycle, 0, 1), .init(.cycle, 1, 1),
  .init(.cycle, 4), .init(.swapMaster, 2), .init(.toggle, 1),
  .init(.swapOrder, 1, 1), .init(.swapDirection, 1, 0), .init(.swapDirection, 2, 1),
  .init(.localRatio, 2, 1, 0.2), .init(.localRatio, 3, 0, 2), .init(.swapSplit, 2),
  .init(.preserve, 0, 1), .init(.toggle, 1), .init(.swapSplit, 1), .init(.cycle, 1),
  .init(.splitRatio, 0, 1, -1), .init(.splitRatio, 0, 0, 0.55),
  .init(.select, 0, 1), .init(.swapMaster, 3), .init(.masterRatio, 0, 1, 0.8),
  .init(.placement, 0, 3), .init(.rotate), .init(.rotate, 0, 1), .init(.swapDirection, 1, 2),
  .init(.masterRatio, 0, 0, 0.4), .init(.swapDirection, 2, 3), .init(.localRatio, 1, 1, 0.3),
  .init(.select, 0, 2), .init(.swapDirection, 1, 1), .init(.swapOrder, 3), .init(.swapSplit, 1),
  .init(.select), .init(.toggle, 2), .init(.preserve), .init(.swapOrder, 99), .init(.focus, 99),
  .init(.focus, 2),
]

func checkReplay() -> Int {
  let key = TilingLayoutID(spaceID: 1, displayID: "main")
  var checks = 0
  for count in [0, 1, 4, 8] {
    for omitted: Set<UInt32> in [[], [3], [1, 2, 3, 4]] {
      for width: CGFloat in [2, 1280] {
        let f = Fixture(
          "replay", .dwindle, count, width, 800, x: -250, y: 10, gap: 6,
          minima: [2: CGSize(width: 550, height: 50)])
        let hidden = Array(omitted.intersection(f.ids))
        var model = TilingModel(activeSpaceID: 1)
        model.topology = SpaceTopology(
          spacesByID: [1: .init(id: 1, displayID: "main", type: .normal)],
          visibleSpaceIDByDisplayID: ["main": 1], spaceIDsByWindowID: [:],
          displaysByID: ["main": .init(visibleFrame: f.bounds)])
        model.spaceSettings.setGap(f.settings.gap, for: 1)
        var layout = model.defaults
        layout.selection = .dwindle
        layout.tree = f.tree
        layout.omittedWindowIDs = Set(hidden)
        model.layouts[key] = layout
        for id in f.ids {
          model.windows[id] = WindowRecord()
          model.windows[id]?.layoutID = key
          model.windows[id]?.minimumSize = f.minima[id]
        }
        let request = Request(f)
        var state = tiler_State(
          config: request.config, bounds: request.bounds, split: 0.5, focus: 0, pending: 0,
          preserve: 0,
          used: 0, planned: 0)
        var tree = request.nodes
        let size = tree.count
        var active = Array(repeating: tiler_Node(), count: size)
        var frames = request.frames
        for (index, step) in sequence.enumerated() {
          let label = "replay n=\(count) width=\(width) hidden=\(hidden) step \(index) \(step)"
          let result = swm_step(
            &state, 1, &tree, size, hidden, hidden.count, &active, size, &frames, size,
            step.action.rawValue, step.id, step.arg, step.value)
          let expected = step.apply(to: &model)
          let plan = model.layoutPlan(for: key)
          let reference = model.layouts[key]!
          verify(
            result == Int64(expected) + 1, "\(label) result \(result), expected \(expected)+1")
          verify(state.pending == model.pendingFocusedWindowID ?? 0, label)
          verify(state.focus == reference.focusedWindowID ?? 0, label)
          verify(
            modes[Int(state.config.mode)] == reference.selection
              && edges[Int(state.config.edge)] == reference.masterPlacement, label)
          verify(
            state.config.ratio == reference.masterRatio && state.split == reference.splitRatio,
            label)
          verify((state.preserve != 0) == reference.preserveSplitDirections, label)
          let decoded = tree.isEmpty ? nil : decodeTree(tree, size - 1)
          verify(decoded == reference.tree, "\(label) tree")
          verify(state.planned == 1 || state.planned == 2, label)
          var actual: Frames? = state.planned == 1 ? [:] : nil
          for i in 0..<Int(state.used) where active[i].id != 0 {
            actual?[active[i].id] = frames[i].rect
          }
          verify(actual == plan, "\(label) frames \(actual as Any) Swift \(plan as Any)")
          checks += 1
        }
      }
    }
  }
  return checks
}

private func verify(_ condition: Bool, _ message: @autoclosure () -> String, line: UInt = #line) {
  if !condition { fatalError(message(), line: line) }
}
