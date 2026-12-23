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
