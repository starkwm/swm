import Foundation
import SwmCore
import Testing

@testable import SwmLib

// Exercise the actual shell, including recursive inputs and asynchronous
// frame completion. Only the OS-facing window and display services are fake.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["SWM_DELIVERY_BENCH"] == "1"))
func benchmarkBloodDelivery() async throws {
  let mode = ProcessInfo.processInfo.environment["SWM_EXPERIMENTAL_BACKEND"] ?? "swift"
  let app = AnimationTestApp(processID: 1)
  let delivery = AnimationFrameDelivery(settlementDelay: 0) { app.backend(for: $0) }
  let reconciler = makeTestReconciler(app, delivery: delivery, automaticallySchedule: true)
  reconciler.animationDuration = 0
  let ids: [UInt32] = [1, 2, 3, 4]
  let tiling = makeTiling(
    windows: ids.map { window(id: $0) },
    memberships: Dictionary(uniqueKeysWithValues: ids.map { ($0, [10]) }),
    frameReconciler: reconciler)
  tiling.initialize()
  let layouts: [LayoutSelection] = [.dwindle, .master, .monocle]
  var delivered = [CGRect]()
  var samples = [UInt64]()
  for batch in 0...7 {
    var elapsed: UInt64 = 0
    for _ in 0..<10 {
      for selection in layouts {
        let start = DispatchTime.now().uptimeNanoseconds
        tiling.send(.setLayout(selection, spaceID: 10))
        // Yield rather than introduce a fixed sleep into every measurement.
        while !reconciler.isIdle && DispatchTime.now().uptimeNanoseconds - start < 3_000_000_000 {
          await Task.yield()
        }
        elapsed += DispatchTime.now().uptimeNanoseconds - start
        try #require(reconciler.isIdle)
        let frames = try #require(tiling.layoutPlan(for: .init(spaceID: 10, displayID: "display")))
        for id in ids {
          let actual = try #require(app.frame(for: id))
          try #require(actual == frames[id])
          delivered.append(actual)
        }
      }
    }
    if batch > 0 { samples.append(elapsed / 30) }
  }
  try #require((tiling.model.checkedInputs > 0) == (mode == "checked"))
  try #require(!tiling.model.fellBack)
  try #require(tiling.model.usesSwiftModel == (mode != "blood"))
  try #require(app.writeCount == 960)
  let path = try #require(ProcessInfo.processInfo.environment["SWM_DELIVERY_REFERENCE"])
  let file = URL(fileURLWithPath: path)
  if mode == "swift" {
    try JSONEncoder().encode(delivered).write(to: file)
  } else {
    let expected = try JSONDecoder().decode([CGRect].self, from: Data(contentsOf: file))
    try #require(delivered == expected)
  }
  print(
    "Delivery \(mode) \(samples.sorted()[3]) ns/change, \(app.writeCount) writes"
  )
}
