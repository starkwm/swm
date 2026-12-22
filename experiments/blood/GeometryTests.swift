import CoreGraphics

extension tiler_Rect {
  init(_ b: CGRect) {
    self.init(x: b.origin.x, y: b.origin.y, w: b.size.width, h: b.size.height)
  }
  var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

let directions: [CardinalDirection] = [.left, .right, .up, .down]

func checkGeometry() -> Int {
  var checks = 0
  let screen = CGRect(x: -1200, y: 20, width: 1200, height: 800)
  let target = CGRect(x: 10, y: -900, width: 900, height: 650)
  let a = CGRect(x: -1100, y: 45, width: 500, height: 400)
  let sets: [Frames] = [
    [:], [1: a], [1: a, 2: screen, 3: target],
    [
      1: .init(x: 0, y: 0, width: 40, height: 40), 8: .init(x: 60, y: 40, width: 40, height: 40),
      7: .init(x: 120, y: 10, width: 40, height: 40),
      2: .init(x: 120, y: -10, width: 40, height: 40),
      9: .init(x: 120, y: -10, width: 40, height: 40),
    ],
  ]
  for frames in sets {
    let ids = frames.keys.sorted(by: >)
    let nodes = ids.map { id in
      var n = tiler_Node()
      n.id = id
      return n
    }
    let rects = ids.map { tiler_Rect(frames[$0]!) }
    for id in ids + [99] {
      for (i, d) in directions.enumerated() {
        let result = swm_neighbor(nodes, ids.count, rects, ids.count, id, UInt32(i))
        precondition(result == UInt64(d.neighbor(of: id, in: frames) ?? 0) + 1)
        checks += 1
      }
    }
  }
  for candidates in [
    [], [screen, target], [a, a, screen], [target, screen], [a.offsetBy(dx: 1, dy: -1)],
  ] {
    let input = ([a] + candidates).map(tiler_Rect.init)
    for tolerance: CGFloat in [0, 1] {
      var output = Array(repeating: UInt64(0), count: input.count)
      precondition(swm_compare(input, input.count, tolerance, &output, input.count) == 1)
      let best = candidates.indices.largestIntersection(with: a) { candidates[$0] }
      let matches: [UInt64] = candidates.map { a.matches($0, tolerance: tolerance) ? 1 : 0 }
      precondition(output == [UInt64((best ?? -1) + 1)] + matches)
      checks += 1
    }
  }
  for gap in [0, 7, 900] {
    let f = Fixture(
      "grid", .master, 1, 1200, 800, gap: gap, padding: .init(top: 13, bottom: 5, left: 7, right: 9)
    )
    var cfg = Request(f).config
    for spec in [
      [0, 2, 1, 1, 1, 1], [3, 2, 1, 1, 2, 1], [3, 2, -1, 6, 8, 0], [4, 4, 0, 0, 4, 4],
      [7, 5, 3, 2, 2, 3],
    ] {
      for bounds in [
        screen, target, .zero, .null, CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100),
        CGRect(x: 0, y: 0, width: -50, height: 20),
      ] {
        let grid = WindowGrid(columnsFirst: spec)
        var rect = tiler_Rect(bounds)
        let status = swm_grid(&cfg, 1, spec.map(Int64.init), 6, &rect, 1)
        precondition(status == 1 || status == 2)
        precondition(
          (status == 1 ? rect.rect : nil) == grid?.frame(in: bounds, settings: f.settings))
        checks += 1
      }
    }
  }
  for window in [a, screen, target, CGRect(x: -1300, y: -40, width: 1500, height: 1000)] {
    let edges: [DockEdge?] = [nil, .bottom, .left, .right]
    let expected =
      [
        WindowDisplayTransfer(windowFrame: window, sourceFrame: screen, targetFrame: target)
          .targetWindowFrame(),
        ScreenGeometry.accessibilityFrame(window, primaryFrame: screen),
      ]
      + edges.map { ScreenGeometry.visibleFrame(window, in: screen, hiddenDockEdge: $0) }
    for (op, b) in expected.enumerated() {
      var input = [window, screen, target].map(tiler_Rect.init)
      precondition(swm_frame(UInt32(op), &input, 3) == 1 && input[0].rect == b)
      checks += 1
    }
  }
  let results: [WindowFrameMutationResult] = [
    .success, .resizeFailed, .resizeFailedAndRollbackFailed, .moveFailed,
    .moveFailedAndRollbackFailed,
  ]
  for to in [
    a, screen, CGRect(origin: a.origin, size: screen.size),
    CGRect(origin: screen.origin, size: a.size), CGRect(x: 1, y: 1, width: 10, height: 10),
  ] {
    for early in [false, true] {
      for mask in 0..<8 {
        let replies = (0..<3).map { UInt32((mask >> $0) & 1) }
        var trace = [UInt32](repeating: 0, count: 3)
        let status = swm_mutation([.init(a), .init(to)], 2, early ? 1 : 0, replies, 3, &trace, 3)
        var expected = [UInt32]()
        func reply(_ code: UInt32) -> Bool {
          expected.append(code)
          return replies[expected.count - 1] != 0
        }
        let result = WindowFrameMutation.apply(
          from: a, to: to, moveBeforeResizeWhenGrowing: early,
          resize: { reply($0 == a.size ? 3 : 1) }, move: { reply($0 == a.origin ? 4 : 2) })
        precondition(
          Int(status) == results.firstIndex(of: result)! + 1 && trace.filter { $0 != 0 } == expected
        )
        checks += 1
      }
    }
  }
  return checks
}

extension WindowGrid {
  fileprivate init?(columnsFirst s: [Int]) {
    self.init(rows: s[1], columns: s[0], x: s[2], y: s[3], width: s[4], height: s[5])
  }
}
