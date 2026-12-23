import CoreGraphics
import Foundation

func flag(_ value: Bool) -> UInt32 { value ? 1 : 0 }
func policy(_ value: Bool?) -> UInt32 { value.map { $0 ? 1 : 2 } ?? 0 }

func requireParity(_ condition: Bool, _ label: @autoclosure () -> String, line: UInt = #line) {
  if !condition { fatalError(label(), line: line) }
}

// Keep tokens stable across rule changes. Equal values must use the same
// token so replacing a rule does not inadvertently repeat a placement.
struct RuleTable {
  private var grids = [WindowGrid]()
  private var displays = [RuleDisplayTarget]()
  private var filters = [[Field]]()
  var rules = [WindowRule]()

  mutating func load(_ rows: [[String]]) throws {
    rules = try rows.map { try WindowRule.parse(arguments: $0) }
    filters = try rows.map { args in
      guard let parsed = parseFields(args) else {
        throw WindowRuleError(message: "unsupported Blood rule")
      }
      return parsed
    }
    for rule in filters {
      if let grid = rule.grid, !grids.contains(grid) { grids.append(grid) }
      if let display = rule.display, !displays.contains(display) { displays.append(display) }
    }
  }

  func decode(_ p: tiler_Placement) -> WindowRulePlacement {
    .init(
      grid: p.grid == 0 ? nil : grids[Int(p.grid) - 1],
      display: p.display == 0 ? nil : displays[Int(p.display) - 1],
      space: p.space == 0 ? nil : Int(p.space))
  }

  func encode(_ window: TilingWindowSnapshot) -> [tiler_Rule] {
    filters.map { args in
      func hit(_ key: Int32, _ value: String?) -> Int32 {
        guard let arg = args.first(where: { abs($0.tag) == key }) else { return 0 }
        guard let value else { return arg.tag < 0 ? -3 : 3 }
        let matched =
          key == 3 ? value == arg.value : try! TextFilter(pattern: arg.value).matches(value)
        return (matched ? 1 : 2) * (arg.tag < 0 ? -1 : 1)
      }
      return tiler_Rule(
        app: hit(1, window.app), title: hit(2, window.title),
        bundle: hit(3, window.bundleID), manage: policy(args.value(5).map { $0 == "on" }),
        grid: args.grid.map { UInt32(grids.firstIndex(of: $0)! + 1) } ?? 0,
        display: args.display.map { UInt32(displays.firstIndex(of: $0)! + 1) } ?? 0,
        space: args.value(8).flatMap(UInt32.init) ?? 0)
    }
  }

  func targets(in ids: [String]) -> [UInt32] {
    displays.map { target in
      switch target {
      case .index(let i): return ids.indices.contains(i - 1) ? UInt32(i) : 0
      case .uuid(let uuid):
        return ids.firstIndex(where: { UUID(uuidString: $0) == uuid }).map { UInt32($0 + 1) } ?? 0
      }
    }
  }
}

struct Field {
  let tag: Int32
  let value: String
}

func parseFields(_ args: [String]) -> [Field]? {
  var data = [UInt8]()
  var ends = [UInt64]()
  let values = args.map { arg in
    data.append(contentsOf: arg.utf8)
    ends.append(UInt64(data.count))
    return String(arg.drop(while: { $0 != "=" }).dropFirst())
  }
  let regex = values.map { flag((try? NSRegularExpression(pattern: $0)) != nil) }
  let uuid = values.map { flag(UUID(uuidString: $0) != nil) }
  let n = args.count
  var tags = Array(repeating: Int32(0), count: n)
  let result = swm_parse(data, data.count, ends, n, regex, n, uuid, n, &tags, n)
  requireParity(result == 1 || result == 2, "parse ABI \(args)")
  return result == 1 ? zip(tags, values).map { Field(tag: $0, value: $1) } : nil
}

extension Array where Element == Field {
  fileprivate func value(_ tag: Int32) -> String? { first { $0.tag == tag }?.value }
  fileprivate var grid: WindowGrid? { value(6).flatMap(WindowGrid.init(argument:)) }
  fileprivate var display: RuleDisplayTarget? {
    value(7).flatMap(RuleDisplayTarget.init(argument:))
  }
}

extension RuleTable {
  func encodePlacement(_ p: WindowRulePlacement) -> tiler_Placement {
    .init(
      grid: p.grid.flatMap { grids.firstIndex(of: $0) }.map { UInt32($0 + 1) } ?? 0,
      display: p.display.flatMap { displays.firstIndex(of: $0) }.map { UInt32($0 + 1) } ?? 0,
      space: UInt32(p.space ?? 0))
  }
}
