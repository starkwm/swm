import CoreGraphics

// Inputs from Tests/SwmCoreTests/Tiling/Layouts, evaluated by both implementations.
func fixtures() -> [Fixture] {
  let wide = CGSize(width: 600, height: 1)
  let tall = CGSize(width: 1, height: 600)
  let rounding = Dictionary(
    uniqueKeysWithValues: (2...7).map {
      (CGWindowID($0), CGSize(width: 1, height: $0 == 2 ? 202 : 199))
    })
  var cases: [Fixture] = [
    .init("longest", .dwindle, 4, 1000, 800, gap: 10),
    .init("portrait", .dwindle, 3, 400, 800, x: -200, y: 20),
    .init("fractional width", .dwindle, 2, 1.5, 1),
    .init("fractional height", .dwindle, 2, 1, 1.5),
    .init("no width", .dwindle, 2, 300, 150, gap: 400),
    .init("no height", .dwindle, 2, 150, 300, gap: 400),
    .init("nested minimum", .dwindle, 3, 1000, 800, gap: 10, minima: [3: wide]),
    .init("infeasible", .dwindle, 2, 1000, 800, minima: [1: wide, 2: wide]),
    .init("odd", .master, 4, 301, 202, x: -301, y: 25, gap: 5),
    .init("lower", .master, 2, 1000, 500, ratio: 0),
    .init("upper", .master, 2, 1000, 500, ratio: 1),
    .init("tiny", .master, 2, 1, 1),
    .init("tiny rows", .master, 3, 2, 1),
    .init("right", .master, 2, 1000, 500, placement: .right),
    .init("raise", .master, 3, 1000, 900, minima: [3: tall]),
    .init("correction", .master, 7, 1600, 1200, minima: rounding),
    .init("transpose", .master, 2, 1000, 800, placement: .top, minima: [1: tall]),
    .init("zero", .monocle, 2, 0, 100),
  ]
  for edge in [MasterPlacement.top, .bottom] {
    for (w, h, gap, n) in [
      (500, 1000, 0, 3), (100, 50, 100, 2), (100, 100, 100, 2), (1, 1, 0, 2), (1, 2, 0, 3),
    ] {
      cases.append(
        .init(edge.rawValue, .master, n, CGFloat(w), CGFloat(h), gap: gap, placement: edge))
    }
  }
  let padding = SpacePadding(top: 5, bottom: 1, left: 9, right: 4)
  for mode in Mode.allCases {
    cases += [
      .init("empty", mode, 0, 0, 0),
      .init("zero width", mode, 1, 0, 1),
      .init("gap", mode, 2, 100, 100, gap: 100),
      .init("padding", mode, 1, 13, 30, padding: padding),
      .init("offset", mode, 3, 917, 511, x: -501, y: 13, gap: 5, padding: padding),
    ]
  }
  // Exercise arbitrary child ordering and stored axes, including a collapsed subtree.
  var tree = TilingTree.branch(
    .leaf(42), .leaf(7), split: .init(ratio: 0.7, direction: .horizontal))
  tree.insert(99, beside: 42, ratio: 0.3)
  tree.insert(15, beside: 7)
  tree.changeSplitRatio(.relative(0.12), containing: 99)
  for root in [tree, tree.removing([42])!, tree.settingSplitRatios(1.2)] {
    cases.append(
      .init(
        "mixed", .dwindle, root.windowIDs.count, 1400, 750, gap: 7,
        minima: [99: wide, 7: tall], tree: root))
  }
  for i in 0..<256 {
    let n = 2 + i % 9
    let sizes = [CGWindowID(n): CGSize(width: i * 13 % 700, height: i * 17 % 500)]
    for mode in Mode.allCases {
      cases.append(
        .init(
          "sweep \(i)", mode, n, CGFloat(i * 97 % 2048) + 0.5,
          CGFloat(i * 41 % 1100) + 0.25, gap: i % 19, padding: padding,
          ratio: CGFloat(i % 13) / 10, placement: MasterPlacement.allCases[i % 4],
          minima: i % 3 == 0 ? [:] : sizes))
    }
  }
  return cases
}
