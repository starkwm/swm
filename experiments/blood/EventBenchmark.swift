import CoreGraphics
import Foundation

// Use IDs outside the original fixtures. Inserting a screen that sorts
// before the others forces old layout references to change slot numbers.
func displayChanges() -> [TilingInput] {
  let names = ["panel-Z", "panel-M", "panel-A"]
  let spaces: [UInt64] = [UInt64.max - 1, 1 << 40, 81]
  var events: [TilingInput] = [.command(.setLayout(.master, spaceID: nil))]
  for iteration in 0..<40 {
    let count = [1, 3, 2, 3][iteration % 4]
    var spacesByID = [UInt64: SpaceTopologyDescriptor]()
    var visibleSpaceIDByDisplayID = [String: UInt64]()
    var spaceIDsByWindowID = [UInt32: Set<UInt64>]()
    var displaysByID = [String: SpaceTopologyDisplay]()
    for i in 0..<count {
      spacesByID[spaces[i]] = .init(id: spaces[i], displayID: names[i], type: .normal)
      visibleSpaceIDByDisplayID[names[i]] = spaces[i]
      displaysByID[names[i]] = .init(
        visibleFrame: CGRect(x: (i - 1) * 1440, y: 30, width: 1440, height: 870))
    }
    let windows = (1...12).map { index in
      let i = (index + iteration / 4) % count
      spaceIDsByWindowID[UInt32(index)] = [spaces[i]]
      return window(UInt32(index), names[i], minimized: (index + iteration) % 11 == 0)
    }
    let topology = SpaceTopology(
      spacesByID: spacesByID, visibleSpaceIDByDisplayID: visibleSpaceIDByDisplayID,
      spaceIDsByWindowID: spaceIDsByWindowID, displaysByID: displaysByID)
    events += [
      .command(.reconcile(reflow: true)), .snapshot(.init(windows: windows, topology: topology)),
      .windowFocused(2), .command(.swapWindowInOrder(2, .next)),
      .command(.cycleMasterPlacement(.next, spaceID: spaces[0])),
    ]
  }
  return events
}

enum ReplayBackend: String, CaseIterable {
  case swift, full, blood, checked
}

// Timed workers use independent state per replay. Every path consumes
// returned effects, including the frame payload, without executing OS writes.
@inline(never)
private func consume(_ update: TilingUpdate) -> Int {
  var value = update.effects.count
  for effect in update.effects {
    switch effect {
    case .applyFrames(let frames), .applyDwindleFrames(_, _, let frames):
      for (id, r) in frames { value &+= Int(id) &+ Int(r.width + r.height) }
    default: break
    }
  }
  return value
}

@inline(never)
private func replay(_ events: [TilingInput], _ backend: ReplayBackend) -> Int {
  var sum = 0
  switch backend {
  case .swift:
    var model = TilingModel()
    for event in events { sum &+= consume(model.update(event)) }
  case .blood, .full:
    var machine = NativeMachine(incremental: backend == .blood)
    for event in events { sum &+= consume(machine.update(event)) }
    precondition(!machine.unsupported)
  case .checked:
    var model = TilingModel()
    var checked = CheckedBackend(activeSpaceID: nil, enabled: true)
    for event in events {
      sum &+= consume(checked.update(event, reference: model.update(event)))
    }
    precondition(checked.accepted == events.count && !checked.fellBack)
  }
  return sum
}

func measureEvents(_ backend: ReplayBackend, _ name: String) {
  if backend == .blood || backend == .full { precondition(blood_thread_enter() == 0) }
  defer { if backend == .blood || backend == .full { blood_thread_leave() } }
  let events = name == "mixed" ? mixedEvents() : displayChanges()
  let expected = replay(events, backend)
  var samples = [UInt64]()
  let repetitions = 10
  for _ in 0..<7 {
    var sum = 0
    let start = DispatchTime.now().uptimeNanoseconds
    for _ in 0..<repetitions { sum &+= replay(events, backend) }
    samples.append((DispatchTime.now().uptimeNanoseconds - start) / UInt64(repetitions))
    precondition(sum == expected * repetitions)
  }
  var usage = rusage()
  precondition(getrusage(RUSAGE_SELF, &usage) == 0)
  let ns = samples.sorted()[3]
  let ms = String(format: "%.3f", Double(ns) / 1e6)
  let rss = String(format: "%.1f", Double(usage.ru_maxrss) / 1_048_576)
  print(
    "\(name)\t\(backend.rawValue)\t\(events.count)\t\(ms)\t\(ns/UInt64(events.count))\t\(rss)\t\(expected)"
  )
}

func benchmarkEvents() throws {
  print("trace\tbackend\tinputs\tms/run\tns/input\tpeak MiB\tchecksum")
  fflush(stdout)
  for name in ["mixed", "screens"] {
    for backend in ReplayBackend.allCases {
      let worker = Process()
      worker.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
      worker.arguments = ["--worker", backend.rawValue, name]
      try worker.run()
      worker.waitUntilExit()
      requireParity(worker.terminationStatus == 0, "replay failed for \(backend)")
    }
  }
}
