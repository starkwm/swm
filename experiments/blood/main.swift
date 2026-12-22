import Foundation

precondition(blood_thread_enter() == 0)
defer { blood_thread_leave() }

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
if CommandLine.arguments.contains("--bench") {
  benchmark()
}
