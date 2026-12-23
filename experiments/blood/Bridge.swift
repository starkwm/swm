import CoreGraphics
import Foundation

typealias Frames = [CGWindowID: CGRect]

enum Action: UInt32 {
  case focus, cycle, swapOrder, swapMaster, swapDirection, select
  case masterRatio, splitRatio, preserve, placement, rotate, localRatio, toggle, swapSplit
}

let modes: [LayoutSelection] = [.dwindle, .master, .monocle]
let edges: [MasterPlacement] = [.left, .right, .top, .bottom]

extension tiler_Rect {
  init(_ b: CGRect) {
    self.init(x: b.origin.x, y: b.origin.y, w: b.size.width, h: b.size.height)
  }
  var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

let directions: [CardinalDirection] = [.left, .right, .up, .down]

func decodeTree(_ output: [tiler_Node], _ i: Int) -> TilingTree {
  let node = output[i]
  if node.id != 0 { return .leaf(node.id) }
  precondition(node.left < i && node.right < i && node.direction <= 2)
  let axis: TilingSplitDirection? = [nil, .vertical, .horizontal][Int(node.direction)]
  return .branch(
    decodeTree(output, Int(node.left)), decodeTree(output, Int(node.right)),
    split: .init(ratio: node.ratio, direction: axis))
}
// Swift walks a Dictionary for global resets. Compare the multiset within
// each consecutive cancellation run while preserving all other ordering.
func ordered(_ update: TilingUpdate) -> TilingUpdate {
  var result = TilingUpdate(result: update.result)
  var batch = [Set<UInt32>]()
  func flush() {
    for ids in batch.sorted(by: { $0.sorted().lexicographicallyPrecedes($1.sorted()) }) {
      result.effects.append(.cancelAnimations(ids))
    }
    batch.removeAll()
  }
  for effect in update.effects {
    if case .cancelAnimations(let ids) = effect {
      batch.append(ids)
    } else {
      flush()
      result.effects.append(effect)
    }
  }
  flush()
  return result
}

// A context leaf can carry an explicitly recorded zero minimum.
func encodeNodes(
  _ tree: TilingTree?, ids: [UInt32], minima: [UInt32: CGSize], markMinimum: Bool = false
) -> [tiler_Node] {
  var buffer = [tiler_Node]()
  buffer.reserveCapacity(tree == nil ? ids.count : max(0, 2 * ids.count - 1))
  func append(_ id: CGWindowID) {
    let m = minima[id] ?? .zero
    buffer.append(
      tiler_Node(
        id: id, direction: markMinimum && minima[id] != nil ? 1 : 0, left: 0, right: 0, ratio: 0,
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
  if let tree = tree { _ = encode(tree) } else { ids.forEach(append) }
  return buffer
}
