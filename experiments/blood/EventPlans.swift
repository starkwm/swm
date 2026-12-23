import CoreGraphics

extension EventMachine {
  func hidden(_ k: TilingLayoutID) -> [UInt32] {
    rows.filter { key($0.layout) == k && ($0.omitted != 0 || $0.floating != 0) }.map(\.id)
  }

  func context(_ k: TilingLayoutID) -> DwindleContext? {
    guard let l = layouts[k], l.settings.selection == .dwindle, visible.contains(k),
      let bounds = topology?.displaysByID[k.displayID]?.visibleFrame
    else { return nil }
    let omit = hidden(k)
    let n = l.nodes.count
    var active = Array(repeating: tiler_Node(), count: n)
    let used = n == 0 ? 0 : Int(swm_edit(l.nodes, n, omit, omit.count, 1, 1, 0, 0, &active, n)) - 1
    requireParity(used >= 0, "project context")
    let tree = used == 0 ? nil : decodeTree(active, used - 1)
    let ids = Set(tree?.windowIDs ?? [])
    return DwindleContext(
      tree: tree, bounds: bounds, settings: settings(k.spaceID),
      minimumSizes: minima.filter { ids.contains($0.key) })
  }

  mutating func reflow(_ ids: [TilingLayoutID]) {
    for k in ids where visible.contains(k) {
      guard var layout = layouts[k], layout.settings.selection != .float,
        let bounds = topology?.displaysByID[k.displayID]?.visibleFrame
      else { continue }
      let frames = layout.plan(
        rows, slot: UInt32(keys.firstIndex(of: k)! + 1), bounds: bounds,
        spacing: settings(k.spaceID), minima: minima)
      layouts[k] = layout
      if layout.settings.selection == .dwindle {
        if frames?.isEmpty != true { attempt(k, 0, success: frames != nil, frames: frames) }
      } else if let frames {
        emit(.applyFrames(frames))
      }
    }
  }

  mutating func attempt(
    _ k: TilingLayoutID?, _ kind: UInt32, number: Int = 0, success: Bool = false,
    id: UInt32 = 0, target: CGRect = .zero, actual: CGRect = .zero, frames: Frames? = nil
  ) {
    let current = k.flatMap(context)
    let old = k.flatMap { contexts[$0] }
    var a = k.flatMap { attempts[$0] } ?? tiler_Attempt()
    let previous = minima[id] ?? .zero
    var sizes = [
      tiler_Rect(CGRect(origin: .zero, size: previous)), tiler_Rect(target), tiler_Rect(actual),
    ]
    let ok = kind == 2 ? old?.tree?.windowIDs.contains(id) == true : success
    let action = swm_attempt(
      &state, 1, &a, 1, kind, flag(current == old), UInt64(bitPattern: Int64(number)), flag(ok),
      &sizes, 3)
    if let k {
      attempts[k] = a.valid == 0 ? nil : a
      if a.valid == 0 { contexts[k] = nil }
      if action == 2 || action == 8 { contexts[k] = current }
    }
    switch action {
    case 1: break
    case 2: emit(.applyDwindleFrames(k!, attempt: Int(a.number), frames!))
    case 3, 8:
      if action == 8 { emit(.cancelAnimations(Set(current?.tree?.windowIDs ?? []))) }
      emit(.log("dwindle layout unsatisfied space=\(k!.spaceID)", level: .warn))
    case 4: send(.schedule)
    case 5: emit(.cancelAnimations(Set(old?.tree?.windowIDs ?? [])))
    case 6, 7:
      let size = sizes[0].rect.size
      minima[id] = size
      emit(.log("window minimum size id: \(id) \(size.width)x\(size.height)", level: .debug))
      if action == 7 { send(.schedule) }
    default: fatalError("attempt ABI \(action)")
    }
  }
}
