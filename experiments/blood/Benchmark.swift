import Foundation

private func measure(_ body: () -> Frames?) -> Int {
  let iterations = 10000
  var checksum = 0
  func batch(_ count: Int) {
    for _ in 0..<count {
      let frames = body()!
      checksum &+= Int(frames[1]!.width) + frames.count
    }
  }
  batch(500)
  var samples = [UInt64]()
  for _ in 0..<7 {
    let start = DispatchTime.now().uptimeNanoseconds
    batch(iterations)
    samples.append(DispatchTime.now().uptimeNanoseconds - start)
  }
  precondition(checksum > 0)
  return Int(samples.sorted()[3]) / iterations
}

func benchmark() {
  print("Median ns/layout (7 x 10000)    Swift    Blood prepared    Blood full")
  for mode in Mode.allCases {
    for n in [4, 10] {
      let f = Fixture(
        "bench", mode, n, 3024, 1964, gap: 5,
        minima: mode == .monocle ? [:] : [2: CGSize(width: 300, height: 250)])
      precondition(compare(f))
      var prepared = Request(f)
      let swift = measure { f.reference() }
      let reused = measure { prepared.result() }
      let full = measure {
        var request = Request(f)
        return request.result()
      }
      print("\(mode) \(n)\t\t\t\(swift)\t\(reused)\t\t\(full)")
    }
  }
}
