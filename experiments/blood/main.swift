import Foundation

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--soak" {
  guard args.count <= 2, let cycles = Int(args.count == 2 ? args[1] : "500"),
    (1...1_000_000).contains(cycles)
  else {
    print("usage: run --soak [cycles: 1...1000000]")
    exit(2)
  }
  try soak(cycles: cycles)
  exit(0)
}
if args.count == 3, args[0] == "--memory-worker", let backend = ReplayBackend(rawValue: args[1]),
  backend != .full, let cycles = Int(args[2]), (1...1_000_000).contains(cycles)
{
  memoryWorker(backend, cycles: cycles)
  exit(0)
}
if args == ["--stress"] {
  precondition(blood_thread_enter() == 0)
  for (seed, windows) in [(42, 12), (1, 4), (100, 24), (999, 48)] {
    stress(seed: UInt64(seed), steps: 25000, windows: windows)
  }
  blood_thread_leave()
  exit(0)
}
if args.first == "--stress" {
  guard args.count == 4, let seed = UInt64(args[1]), let steps = Int(args[2]), steps > 0,
    let windows = Int(args[3]), (1...256).contains(windows)
  else {
    print("usage: run --stress SEED STEPS WINDOWS (1...256)")
    exit(2)
  }
  precondition(blood_thread_enter() == 0)
  stress(seed: seed, steps: steps, windows: windows)
  blood_thread_leave()
  exit(0)
}
if args.count == 3 && args[0] == "--worker", let backend = ReplayBackend(rawValue: args[1]) {
  measureEvents(backend, args[2])
  exit(0)
}
guard args.isEmpty || args == ["--bench"] || args == ["--events"] else {
  print("usage: run [--bench|--events|--stress [seed steps windows]|--soak [cycles]]")
  exit(2)
}
precondition(blood_thread_enter() == 0)

func compare(_ f: Fixture) -> Bool {
  var request = Request(f)
  let expected = f.reference()
  let actual = request.result()
  guard expected == actual else {
    fatalError("\(f.name) \(f.mode) \(f.bounds) Swift \(expected as Any) Blood \(actual as Any)")
  }
  return expected != nil
}

let cases = fixtures()
let rejected = cases.filter { !compare($0) }.count
print(
  "Matched \(cases.count) layouts including \(rejected) nil results, and \(checkTrees()) tree edits"
)

print("Matched \(checkGeometry()) geometry and \(checkTopology()) topology cases")
print("Matched \(checkReplay()) persistent command steps")
print("Matched \(checkParsing()) parser cases and \(try checkRules()) rule cases")
print("Matched \(try checkReconciliation()) reconciliation snapshots")
print("Matched \(try checkEvents()) event updates")
if args == ["--bench"] { benchmark() }
checkStore()
blood_thread_leave()
print("Matched \(checkShellQueries()) shell query steps")
if !args.isEmpty { try benchmarkEvents() }
