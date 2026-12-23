import AppKit
import SwmCore
import Testing

@testable import SwmLib

// Run only through "daemon live". Select by child PID, then verify the AX
// identity of every target before creating a frame writer.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["SWM_LIVE_PANELS"] != nil))
func benchmarkLiveBlood() async throws {
  let env = ProcessInfo.processInfo.environment
  try #require(AXIsProcessTrusted(), "Live delivery requires Accessibility access")
  let mode = try #require(env["SWM_EXPERIMENTAL_BACKEND"])
  let helper = Process()
  helper.executableURL = URL(fileURLWithPath: try #require(env["SWM_LIVE_PANELS"]))
  try helper.run()
  defer {
    if helper.isRunning { helper.terminate() }
    helper.waitUntilExit()
  }
  let pid = helper.processIdentifier
  let client = AccessibilityClient.shared
  let app = client.applicationElement(for: pid)
  var elements = [AXUIElement]()
  for _ in 0..<100 {
    try #require(helper.isRunning)
    elements = client.windowElements(for: app)
    if elements.count == 4 { break }
    try await Task.sleep(for: .milliseconds(30))
  }
  try #require(elements.count == 4)
  var backends = [CGWindowID: AnimationFrameBackend]()
  for element in elements {
    try #require(client.processID(for: element) == pid)
    try #require(client.subrole(for: element) == "AXFloatingWindow")
    let id = try #require(client.optionalWindowID(for: element))
    let name = try #require(client.stringAttribute(for: element, attribute: kAXTitleAttribute))
    try #require(name.hasPrefix("swm live test "))
    backends[id] = AnimationAXHandles(window: element, application: app).backend(processID: pid)
  }
  let ids = backends.keys.sorted()
  try #require(ids.count == 4)
  let screen = try #require(NSScreen.screens.first)
  let visible = screen.visibleFrame
  let bounds = CGRect(
    x: visible.minX.rounded(.up), y: (screen.frame.maxY - visible.maxY).rounded(.up),
    width: min(800, floor(visible.width / 4) * 4), height: min(600, floor(visible.height / 6) * 6))
  try #require(bounds.width >= 600 && bounds.height >= 420)
  var delivered = [CGRect]()
  var reports = [String]()
  for delay in [0.0, 0.1] {
    let delivery = AnimationFrameDelivery(settlementDelay: delay) { backends[$0] }
    let reconciler = WindowFrameReconciler(
      currentFrame: { backends[$0]?.read() }, delivery: delivery)
    let tiling = makeTiling(
      windows: { ids.map { window(id: $0) } },
      memberships: { Dictionary(uniqueKeysWithValues: ids.map { ($0, [10]) }) },
      displayBounds: { bounds }, frameReconciler: reconciler)
    tiling.initialize()
    var timings = [UInt64]()
    for round in 0..<12 {
      for selection in [LayoutSelection.dwindle, .master, .monocle] {
        let start = DispatchTime.now().uptimeNanoseconds
        tiling.send(.setLayout(selection, spaceID: 10))
        while !reconciler.isIdle && DispatchTime.now().uptimeNanoseconds - start < 3_000_000_000 {
          if delay == 0 { await Task.yield() } else { try await Task.sleep(for: .milliseconds(1)) }
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        try #require(reconciler.isIdle)
        let plan = try #require(tiling.layoutPlan(for: .init(spaceID: 10, displayID: "display")))
        for id in ids {
          let actual = try #require(backends[id]?.read())
          try #require(actual == plan[id], "AX frame differs from \(selection) plan")
          delivered.append(actual)
        }
        if round >= 2 { timings.append(elapsed) }
      }
    }
    try #require(!tiling.model.fellBack)
    try #require((tiling.model.checkedInputs > 0) == (mode == "checked"))
    try #require(tiling.model.usesSwiftModel == (mode != "blood"))
    timings.sort()
    reports.append(
      "Live \(mode) delay=\(delay) samples=\(timings.count) median=\((timings[14]+timings[15])/2) p95=\(timings[28]) ns/change"
    )
  }
  let file = URL(fileURLWithPath: try #require(env["SWM_DELIVERY_REFERENCE"]))
  if mode == "swift" {
    try JSONEncoder().encode(delivered).write(to: file, options: .atomic)
  } else {
    let reference = try JSONDecoder().decode([CGRect].self, from: Data(contentsOf: file))
    try #require(delivered == reference)
  }
  for report in reports { print(report) }
  print("Verified \(delivered.count) AX frames for \(mode)")
}
