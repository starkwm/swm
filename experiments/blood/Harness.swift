import CoreGraphics
import Foundation

typealias Frames = [CGWindowID: CGRect]

enum Mode: UInt32, CaseIterable {
  case dwindle, master, monocle
}

struct Fixture {
  let name: String
  let mode: Mode
  let bounds: CGRect
  let settings: SpaceSettings
  let ids: [CGWindowID]
  let tree: TilingTree?
  let ratio: CGFloat
  let placement: MasterPlacement
  let minima: [CGWindowID: CGSize]

  init(
    _ name: String, _ mode: Mode, _ count: Int, _ width: CGFloat, _ height: CGFloat,
    x: CGFloat = 0, y: CGFloat = 0, gap: Int = 0, padding: SpacePadding = .zero,
    ratio: CGFloat = 0.5, placement: MasterPlacement = .left,
    minima: [CGWindowID: CGSize] = [:], tree: TilingTree? = nil
  ) {
    self.name = name
    self.mode = mode
    bounds = CGRect(x: x, y: y, width: width, height: height)
    settings = SpaceSettings(padding: padding, gap: gap)
    self.ratio = ratio
    self.placement = placement
    self.minima = minima
    ids = tree?.windowIDs ?? (0..<count).map { CGWindowID($0 + 1) }
    var root = tree
    if mode == .dwindle && root == nil {
      for id in ids {
        if root == nil { root = .leaf(id) } else { root?.insert(id, beside: nil, ratio: ratio) }
      }
    }
    self.tree = root
  }

  @inline(never)
  func reference() -> Frames? {
    switch mode {
    case .dwindle:
      DwindleLayout().layout(tree: tree, in: bounds, settings: settings, minimumSizes: minima)
    case .master:
      MasterLayout().layout(
        windowIDs: ids, in: bounds, settings: settings, masterRatio: ratio,
        placement: placement, minimumSizes: minima)
    case .monocle:
      MonocleLayout().layout(windowIDs: ids, in: bounds, settings: settings)
    }
  }
}

struct Request {
  var config: tiler_Config
  var bounds: tiler_Rect
  let nodes: [tiler_Node]
  var frames: [tiler_Rect]

  init(_ f: Fixture) {
    let p = f.settings.padding
    let edge: UInt32 =
      switch f.placement {
      case .left: 0
      case .right: 1
      case .top: 2
      case .bottom: 3
      }
    config = tiler_Config(
      mode: f.mode.rawValue, edge: edge, minima: f.minima.isEmpty ? 0 : 1,
      gap: Double(f.settings.gap), ratio: f.ratio, top: Double(p.top), bottom: Double(p.bottom),
      left: Double(p.left), right: Double(p.right))
    let b = f.bounds
    bounds = tiler_Rect(x: b.minX, y: b.minY, w: b.width, h: b.height)
    var buffer = [tiler_Node]()
    buffer.reserveCapacity(f.tree == nil ? f.ids.count : 2 * f.ids.count - 1)
    func append(_ id: CGWindowID) {
      let m = f.minima[id] ?? .zero
      buffer.append(
        tiler_Node(
          id: id, direction: 0, left: 0, right: 0, ratio: 0,
          width: m.width, height: m.height))
    }
    func encode(_ tree: TilingTree) -> UInt64 {
      switch tree {
      case .leaf(let id): append(id)
      case .branch(let a, let b, let split):
        let left = encode(a)
        let right = encode(b)
        let axis: UInt32 =
          switch split.direction {
          case nil: 0
          case .vertical: 1
          case .horizontal: 2
          }
        buffer.append(
          tiler_Node(
            id: 0, direction: axis, left: left, right: right,
            ratio: split.ratio, width: 0, height: 0))
      }
      return UInt64(buffer.count - 1)
    }
    if let tree = f.tree { _ = encode(tree) } else { f.ids.forEach(append) }
    nodes = buffer
    frames = Array(repeating: tiler_Rect(), count: buffer.count)
  }

  mutating func invoke() -> Bool {
    let count = nodes.count
    let status = swm_layout(&config, 1, &bounds, 1, nodes, count, &frames, count)
    precondition(status == 1 || status == 2, "ABI error \(status), trap \(blood_last_trap_code())")
    return status == 1
  }

  @inline(never)
  mutating func result() -> Frames? {
    guard invoke() else { return nil }
    var result = Frames()
    for i in nodes.indices where nodes[i].id != 0 {
      let r = frames[i]
      result[nodes[i].id] = CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
    }
    return result
  }
}
