import Foundation

let args = Array(CommandLine.arguments.dropFirst())
if args.count == 3 && args[0] == "--worker", let backend = ReplayBackend(rawValue: args[1]) {
  measureEvents(backend, args[2])
  exit(0)
}
guard args.isEmpty || args == ["--bench"] || args == ["--events"] else {
  print("usage: run [--bench|--events]")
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
