import Darwin
import Foundation

// All choices depend only on the seed and input index. No dictionary iteration
// or wall-clock state is used, including when generating delayed callbacks.
private struct Stream {
  var seed: UInt64
  var windows: Int
  var step = 0

  mutating func pick(_ count: Int) -> Int {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1
    return Int(seed >> 32) % count
  }

  mutating func snapshot() -> TilingInput {
    let screens = pick(5) == 0 ? ["A"] : displays
    var live = [TilingWindowSnapshot]()
    for i in 1...windows where pick(8) != 0 {
      let display = screens[pick(screens.count)]
      live.append(
        window(
          UInt32(i), display, minimized: pick(8) == 0, dialog: pick(23) == 0,
          missing: pick(16) == 0, resizable: pick(17) != 0))
    }
    return .snapshot(
      .init(
        windows: live,
        topology: world(live, screens: screens, shared: screens.count == 1, hidden: pick(10) == 0)))
  }

  mutating func next() -> TilingInput {
    step += 1
    if step == 1 { return .command(.setLayout(.dwindle, spaceID: nil)) }
    if step == 2 || step % 13 == 0 { return snapshot() }
    let id = UInt32(1 + pick(windows))
    let space: UInt64 = pick(2) == 0 ? 10 : 11
    switch pick(32) {
    case 0: return .activeSpaceChanged(space)
    case 1: return .activeSpaceUnavailable
    case 2:
      return .command(.setLayout((modes + [.float])[pick(4)], spaceID: pick(3) == 0 ? nil : space))
    case 3: return .command(.changeSplitRatio(.relative(pick(2) == 0 ? 0.1 : -0.1), spaceID: space))
    case 4: return .command(.setSplitDirectionPreservation(pick(2) == 0, spaceID: nil))
    case 5: return .command(.toggleDwindleSplit(id))
    case 6: return .command(.swapDwindleSplit(id))
    case 7: return .command(.changeDwindleSplitRatio(.relative(-0.1), id))
    case 8: return .command(.swapWindow(id, directions[pick(4)]))
    case 9: return .command(.setWindowLayout(.toggle, id))
    case 10: return .command(.swapWindowInOrder(id, .prev))
    case 11: return .command(.setGap(pick(20), spaceID: nil))
    case 12: return .command(.reflow(spaceID: nil))
    case 13: return .windowFocused(id)
    case 14: return .windowFrameChanged(id)
    case 15: return .timerFired(.reconcile)
    case 16: return .timerFired(.membershipPoll)
    case 17: return .command(.cycleMasterPlacement(.next, spaceID: space))
    case 18: return .command(.reconcile(reflow: pick(2) == 0))
    case 19: return .interactionEnded
    case 20: return .command(.cancelAnimations)
    case 21: return .command(.swapWindowWithMaster(id))
    case 22: return .snapshot(.init(windows: [], topology: nil))
    case 23:
      return .frameRefused(
        id, target: CGRect(x: 0, y: 0, width: 120, height: 80),
        actual: CGRect(x: 0, y: 0, width: 120 + pick(130), height: 80 + pick(100)))
    case 24:
      return .dwindleFramesDelivered(
        .init(spaceID: space, displayID: space == 10 ? "A" : "B"), attempt: pick(step),
        results: [id: pick(2) == 0])
    case 25: return .membershipRead([id: [space]])
    case 26: return .factsRead(stillUnavailable: [], checked: [id])
    default: return snapshot()
    }
  }
}

func stress(seed: UInt64, steps: Int, windows: Int) {
  print("Stress seed=\(seed) steps=\(steps) windows=\(windows)")
  fflush(stdout)
  var stream = Stream(seed: seed, windows: windows)
  var t = Trace()
  for _ in 0..<steps { t.run([stream.next()]) }
  print(
    "Matched \(t.steps) inputs, \(t.native.increments) direct, \(t.native.layoutUpdates) layout")
}

// Read current memory, since a high-water mark cannot show recovery.
private func memorySample() -> (rss: UInt64, heap: UInt64) {
  var info = mach_task_basic_info()
  var count = mach_msg_type_number_t(
    MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
  let rc = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
    }
  }
  precondition(rc == KERN_SUCCESS)
  var stats = malloc_statistics_t()
  malloc_zone_statistics(nil, &stats)
  return (info.resident_size, UInt64(stats.size_in_use))
}

// Keep one backend alive, with a fixed input footprint and bounded window IDs.
// Every period ends at the same point in the same workload.
func memoryWorker(_ backend: ReplayBackend, cycles: Int) {
  let inputs = mixedEvents() + displayChanges()
  var model = ShellBackend(activeSpaceID: nil, mode: backend.rawValue)
  var checksum = 0
  func cycle() {
    for input in inputs { checksum &+= consume(model.update(input)) }
  }
  for _ in 0..<10 { cycle() }
  let start = memorySample()
  var peak = start.rss
  var middle = start
  for index in 1...cycles {
    cycle()
    let sample = memorySample()
    if index == cycles / 2 { middle = sample }
    peak = max(peak, sample.rss)
  }
  let end = memorySample()
  requireParity(!model.fellBack, "checked fallback")
  if backend == .checked {
    requireParity(model.checkedInputs == (10 + cycles) * inputs.count, "missed input")
  }
  print(
    backend.rawValue, cycles * inputs.count, start.rss / 1024, middle.rss / 1024, end.rss / 1024,
    peak / 1024,
    start.heap / 1024, middle.heap / 1024, end.heap / 1024, checksum)
}

func soak(cycles: Int) throws {
  print(
    "mode inputs rssStartKiB rssMidKiB rssEndKiB rssMaxKiB heapStartKiB heapMidKiB heapEndKiB checksum"
  )
  var expected: Substring?
  for backend in [ReplayBackend.swift, .blood, .checked] {
    let worker = Process()
    worker.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    worker.arguments = ["--memory-worker", backend.rawValue, String(cycles)]
    let pipe = Pipe()
    worker.standardOutput = pipe
    try worker.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    worker.waitUntilExit()
    let line = String(decoding: output, as: UTF8.self)
    print(line, terminator: "")
    fflush(stdout)
    requireParity(worker.terminationStatus == 0, "memory worker failed: \(backend)")
    let sum = line.split(whereSeparator: \.isWhitespace).last
    requireParity(sum != nil && (expected == nil || expected == sum), "effect checksum mismatch")
    expected = sum
  }
}
