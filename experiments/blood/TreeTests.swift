import CoreGraphics

private enum Edit: UInt32 {
  case insert, remove, absolute, relative, toggle, swap, setAll, clear, swapWindows, resolve
}

func checkTrees() -> Int {
  var checks = 0
  func check(
    _ source: TilingTree, _ edit: Edit, _ target: UInt32 = 0, beside: UInt32 = 0,
    value: CGFloat = 0.5, hiding: Set<UInt32> = []
  ) {
    let f = Fixture(
      "tree", .dwindle, source.windowIDs.count, 1000, 800, gap: 10,
      minima: [3: CGSize(width: 810, height: 1)], tree: source)
    var request = Request(f)
    var expected: TilingTree? = source
    let applied: Bool
    switch edit {
    case .resolve:
      expected = DwindleLayout().resolvingSplitDirections(
        in: source, bounds: f.bounds,
        settings: f.settings, hiding: hiding, minimumSizes: f.minima)
      applied = true
    case .swapWindows:
      applied = expected!.swap(target, with: beside)
    case .insert:
      expected?.insert(target, beside: beside == 0 ? nil : beside, ratio: value)
      applied = expected != source
    case .remove:
      expected = source.removing(hiding)
      applied = true
    case .absolute, .relative:
      let change: LayoutRatioChange = edit == .absolute ? .absolute(value) : .relative(value)
      applied = expected?.changeSplitRatio(change, containing: target, hiding: hiding) != nil
    case .toggle:
      applied = expected!.toggleSplitDirection(containing: target, hiding: hiding)
    case .swap:
      applied = expected!.swapSplit(containing: target, hiding: hiding)
    case .setAll:
      expected = source.settingSplitRatios(value)
      applied = true
    case .clear:
      expected = source.clearingSplitDirections()
      applied = true
    }
    let nodes = request.nodes
    let capacity = nodes.count + 2
    var output = Array(repeating: tiler_Node(), count: capacity)
    let count =
      edit == .resolve
      ? swm_resolve(
        &request.config, 1, &request.bounds, 1, nodes, nodes.count, Array(hiding),
        hiding.count, &output, capacity)
      : swm_edit(
        nodes, nodes.count, Array(hiding), hiding.count, edit.rawValue,
        target, beside, value, &output, capacity)
    let label = "\(edit) target \(target) hiding \(hiding)"
    precondition(count == -1 || (1...Int64(capacity + 1)).contains(count), label)
    precondition((count > 0) == applied, label)
    if applied {
      let actual = count == 1 ? nil : decodeTree(output, Int(count) - 2)
      precondition(actual == expected, label)
    }
    checks += 1
  }
  let vertical = TilingSplit(ratio: 0.5, direction: .vertical)
  for split in [vertical, .equal] {
    let tree = TilingTree.branch(
      .leaf(1), .branch(.leaf(2), .leaf(3), split: split), split: vertical)
    check(tree, .insert, 4)
    check(tree, .insert, 4, beside: 99)
    check(tree, .insert, 4, beside: 1, value: 0.3)
    check(tree, .insert, 3, beside: 1)
    check(tree, .insert, 0)
    check(tree, .setAll, value: 0.6)
    check(tree, .clear)
    check(tree, .swapWindows, 2, beside: 1)
    check(tree, .swapWindows, 2, beside: 2)
    check(tree, .swapWindows, 2, beside: 99)
    for hidden: Set<UInt32> in [[], [3], [1, 3], [1, 2, 3]] {
      check(tree, .resolve, hiding: hidden)
      check(tree.clearingSplitDirections(), .resolve, hiding: hidden)
      check(tree, .remove, hiding: hidden)
      for id: UInt32 in [1, 2, 3, 99] {
        check(tree, .relative, id, value: 0.2, hiding: hidden)
        check(tree, .absolute, id, value: 2, hiding: hidden)
        check(tree, .toggle, id, hiding: hidden)
        check(tree, .swap, id, hiding: hidden)
      }
    }
  }
  return checks
}

func decodeTree(_ output: [tiler_Node], _ i: Int) -> TilingTree {
  let node = output[i]
  if node.id != 0 { return .leaf(node.id) }
  precondition(node.left < i && node.right < i && node.direction <= 2)
  let axis: TilingSplitDirection? = [nil, .vertical, .horizontal][Int(node.direction)]
  return .branch(
    decodeTree(output, Int(node.left)), decodeTree(output, Int(node.right)),
    split: .init(ratio: node.ratio, direction: axis))
}
