import CoreGraphics
import Foundation

private let selections = modes + [.float]

extension Layout {
  fileprivate mutating func control(
    _ action: Action, id: UInt32 = 0, arg: UInt32 = 0, value: Double = 0,
    hidden: [UInt32] = [], bounds: CGRect = .zero, spacing: SpaceSettings = .defaults,
    minima: [UInt32: CGSize] = [:]
  ) -> (Int32, Double) {
    var s = tiler_State()
    s.config.mode = UInt32(selections.firstIndex(of: settings.selection)!)
    s.config.ratio = settings.masterRatio
    s.config.edge = UInt32(edges.firstIndex(of: settings.masterPlacement)!)
    s.split = settings.splitRatio
    s.preserve = flag(settings.preserveSplitDirections)
    s.focus = focus
    s.bounds = tiler_Rect(bounds)
    s.config.gap = Double(spacing.gap)
    s.config.top = Double(spacing.padding.top)
    s.config.bottom = Double(spacing.padding.bottom)
    s.config.left = Double(spacing.padding.left)
    s.config.right = Double(spacing.padding.right)
    s.config.minima = flag(!minima.isEmpty)
    for i in nodes.indices where nodes[i].id != 0 {
      let size = minima[nodes[i].id] ?? .zero
      nodes[i].width = size.width
      nodes[i].height = size.height
    }
    let n = nodes.count
    var scratch = Array(repeating: tiler_Node(), count: n)
    var frames = Array(repeating: tiler_Rect(), count: n)
    var result = value
    let status = swm_control(
      &s, 1, &nodes, n, hidden, hidden.count, &scratch, n, &frames, n,
      action.rawValue, id, arg, &result, 1)
    requireParity(status > 0, "control ABI")
    settings = .init(
      selection: selections[Int(s.config.mode)], masterRatio: s.config.ratio,
      masterPlacement: edges[Int(s.config.edge)], splitRatio: s.split,
      preserveSplitDirections: s.preserve != 0)
    focus = s.focus
    return (status, result)
  }
}

extension EventMachine {
  private mutating func configure(
    _ action: Action, _ spaceID: UInt64?, arg: UInt32 = 0,
    change: LayoutRatioChange? = nil
  ) {
    let ids = layouts.keys.filter { spaceID == nil || $0.spaceID == spaceID }.sorted()
    if spaceID != nil && ids.isEmpty {
      output.result = .ignored
      return
    }
    if action == .select && spaceID == nil { emit(.cancelAllAnimations) }
    retry(ids)
    var seed = Layout(settings: spaceID == nil ? defaults : layouts[ids[0]]!.settings)
    let value = change?.amount ?? 0
    let code = change?.relativeFlag ?? arg
    let (status, _) = seed.control(action, arg: code, value: value)
    if spaceID == nil { defaults = seed.settings }
    var apply = [TilingLayoutID]()
    for k in ids {
      var l = layouts[k]!
      let result: Int32
      switch action {
      case .masterRatio: result = l.control(action, value: seed.settings.masterRatio).0
      case .splitRatio: result = l.control(action, value: seed.settings.splitRatio).0
      case .rotate:
        result =
          l.control(.placement, arg: UInt32(edges.firstIndex(of: seed.settings.masterPlacement)!)).0
      default: result = l.control(action, arg: arg).0
      }
      layouts[k] = l
      if result == 4 { apply.append(k) }
    }
    if action == .rotate { output.result = .masterPlacement(seed.settings.masterPlacement) }
    if status == 3 { send(.request) } else { reflow(apply) }
  }

  private mutating func edit(
    _ action: Action, _ id: UInt32, arg: UInt32 = 0, value: Double = 0,
    floating: Frames = [:]
  ) {
    guard let k = key(prior[id] ?? 0), var l = layouts[k] else {
      output.result = .ignored
      return
    }
    if decisions[id]?.floating == 1 || l.settings.selection == .float {
      guard action == .swapDirection, visible.contains(k), let source = floating[id] else {
        output.result = .ignored
        return
      }
      let ids = floating.keys.sorted()
      let nodes = ids.map { id in
        var n = tiler_Node()
        n.id = id
        return n
      }
      let frames = ids.map { tiler_Rect(floating[$0]!) }
      let neighbor = UInt32(swm_neighbor(nodes, ids.count, frames, ids.count, id, arg) - 1)
      guard let other = floating[neighbor] else {
        output.result = .ignored
        return
      }
      emit(.applyFrames([id: other, neighbor: source]))
      return
    }
    if (action == .toggle || action == .swapDirection) && !visible.contains(k) {
      output.result = .ignored
      return
    }
    let (status, selected) = l.control(
      action, id: id, arg: arg, value: value, hidden: hidden(k),
      bounds: topology?.displaysByID[k.displayID]?.visibleFrame ?? .zero,
      spacing: settings(k.spaceID), minima: minima)
    layouts[k] = l
    if status == 1 {
      output.result = .ignored
      return
    }
    retry([k])
    if action == .localRatio { output.result = .splitRatio(selected) }
    reflow([k])
  }

  private mutating func changeSpace(_ id: UInt64?, _ body: (inout SpaceSettings) -> Void) {
    var base = space.defaults
    var overrides = space.bySpaceID
    if let id {
      body(&overrides[id, default: base])
    } else {
      body(&base)
      for k in overrides.keys { body(&overrides[k]!) }
    }
    space = .init(defaults: base, bySpaceID: overrides)
    reflow(visible.filter { id == nil || $0.spaceID == id })
  }

  mutating func perform(_ c: TilingCommand) {
    switch c {
    case .setLayout(let selection, let id):
      configure(.select, id, arg: UInt32(selections.firstIndex(of: selection)!))
    case .changeMasterRatio(let change, let id): configure(.masterRatio, id, change: change)
    case .setMasterPlacement(let edge, let id):
      configure(.placement, id, arg: UInt32(edges.firstIndex(of: edge)!))
    case .cycleMasterPlacement(let direction, let id):
      configure(.rotate, id, arg: flag(direction == .prev))
    case .changeSplitRatio(let change, let id): configure(.splitRatio, id, change: change)
    case .setSplitDirectionPreservation(let enabled, let id):
      configure(.preserve, id, arg: flag(enabled))
    case .restoreLayoutSettings(let base, let saved):
      defaults = base
      output.result = .ignored
      for k in layouts.keys.sorted() {
        var l = layouts[k]!
        let next = saved[k] ?? base
        if l.settings == next { continue }
        if l.settings.selection != next.selection {
          emit(.cancelAnimations(Set(l.nodes.map(\.id).filter { $0 != 0 })))
        }
        if l.settings.splitRatio != next.splitRatio {
          _ = l.control(.splitRatio, value: next.splitRatio)
        }
        if l.settings.preserveSplitDirections != next.preserveSplitDirections {
          _ = l.control(.preserve, arg: flag(next.preserveSplitDirections))
        }
        l.settings = next
        layouts[k] = l
        output.result = .done
      }
    case .reflow(let id): reflow(visible.filter { id == nil || $0.spaceID == id })
    case .swapWindow(let id, let direction, let frames):
      edit(.swapDirection, id, arg: UInt32(directions.firstIndex(of: direction)!), floating: frames)
    case .swapWindowInOrder(let id, let direction):
      edit(.swapOrder, id, arg: flag(direction == .prev))
    case .swapWindowWithMaster(let id): edit(.swapMaster, id)
    case .setWindowLayout(let selection, let id):
      let normal = topology?.spaceIDsByWindowID[id]?.filter {
        topology?.spacesByID[$0]?.type == .normal
      }
      let origin = key(prior[id] ?? 0)
      let code: UInt32 = selection == .float ? 1 : selection == .tile ? 2 : 3
      send(
        .overrideWindow, normal?.count == 1 && origin != nil ? code : 0,
        spaceID: UInt64(decisions[id]?.floating ?? 0), windowID: id,
        specific: origin.map { .reflowLayouts(of: id, from: $0) })
    case .changeDwindleSplitRatio(let change, let id):
      edit(.localRatio, id, arg: change.relativeFlag, value: change.amount)
    case .toggleDwindleSplit(let id): edit(.toggle, id)
    case .swapDwindleSplit(let id): edit(.swapSplit, id)
    case .setGap(let gap, let id): changeSpace(id) { $0.gap = max(0, gap) }
    case .setPadding(let padding, let sides, let id):
      changeSpace(id) { item in for side in sides { item.padding[side] = padding[side] } }
    case .restoreSpaceSettings(let snapshot):
      if space == snapshot { output.result = .ignored }
      space = snapshot
    case .setRules(let rules):
      do {
        var replacement = table
        try replacement.load(
          rules.map { rule in
            let fields = try JSONDecoder().decode(
              [String: String].self, from: JSONEncoder().encode(rule))
            return fields.map { "\($0.key)=\($0.value)" }
          })
        table = replacement
      } catch {
        unsupported = true
        return
      }
      send(
        .rules,
        flag(rules.contains { $0.space != nil }) + 2 * flag(rules.contains { $0.display != nil }))
    case .reconcile(let reflow): send(.request, flag(reflow))
    case .cancelAnimations: send(.cancel)
    }
  }
}

extension LayoutRatioChange {
  fileprivate var amount: Double {
    switch self {
    case .relative(let v), .absolute(let v): v
    }
  }
  fileprivate var relativeFlag: UInt32 {
    if case .relative = self { return 1 }
    return 0
  }
}
