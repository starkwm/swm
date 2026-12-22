import CoreGraphics

func checkTopology() -> Int {
  var checks = 0
  let types: [SpaceType] = [.normal, .normal, .fullscreen, .unknown]
  let large = UInt64.max - 100
  for servers: [UInt32] in [[1, 2], [9, 9], [9, 2], [1, 1]] {
    let spaces = types.enumerated().map { i, type in
      tiler_Space(id: large + UInt64(i), display: servers[i % 2], normal: type == .normal ? 1 : 0)
    }
    let descriptors = Dictionary(
      uniqueKeysWithValues: spaces.enumerated().map { i, s in
        (s.id, SpaceTopologyDescriptor(id: s.id, displayID: String(s.display), type: types[i]))
      })
    for displays: [UInt32] in [[], [1], [1, 2]] {
      let screens = Dictionary(
        uniqueKeysWithValues: displays.map {
          (String($0), SpaceTopologyDisplay(visibleFrame: .zero))
        })
      for visible: [UInt32: UInt64] in [
        [:], [servers[0]: large], [1: large, 2: large + 2], [9: large + 1, 8: 0],
      ] {
        let rows = visible.map { tiler_Space(id: $0.value, display: $0.key, normal: 0) }
        for ids: [UInt64] in [
          [], [large], [large + 1], [large, large + 1], [large, large + 2, large + 3, 0],
        ] {
          let reference = SpaceTopology(
            spacesByID: descriptors,
            visibleSpaceIDByDisplayID: Dictionary(
              uniqueKeysWithValues: visible.map { (String($0.key), $0.value) }),
            spaceIDsByWindowID: [42: Set(ids)], displaysByID: screens)
          for current: UInt32 in [0, 1, 2, 9] {
            let count = spaces.count * (1 + displays.count)
            var flags = Array(repeating: UInt32(0), count: count)
            precondition(
              swm_topology(
                spaces, spaces.count, rows, rows.count, displays, displays.count, ids, ids.count,
                current, &flags, count) == 1)
            let selected = reference.layoutID(for: 42, on: current == 0 ? nil : String(current))
            var expected = [UInt32]()
            for s in spaces {
              expected.append(reference.normalSpaceIDs(for: 42).contains(s.id) ? 1 : 0)
              for d in displays {
                let key = TilingLayoutID(spaceID: s.id, displayID: String(d))
                var bits: UInt32 = reference.layoutIDs.contains(key) ? 1 : 0
                if reference.visibleLayoutIDs.contains(key) { bits += 2 }
                if selected == key { bits += 4 }
                expected.append(bits)
              }
            }
            precondition(flags == expected, "topology \(servers) \(displays) \(visible) \(ids)")
            checks += 1
          }
        }
      }
    }
  }
  return checks
}
