import CoreGraphics
import Foundation

func checkRules() throws -> Int {
  var table = RuleTable()
  let rows = [
    ["app=^Edit", "manage=on", "space=2"],
    ["title!=Draft", "grid=2:1:1:0:1:1", "display=1"],
    ["bundle-id!=app.ignored", "manage=off", "space=1"],
    ["title=^$", "display=2", "grid=4:3:0:0:2:1"],
    ["app!=Editor", "bundle-id=app.ignored", "manage=on"],
  ]
  var count = 0
  for order in [rows, Array(rows.reversed())] {
    try table.load(order)
    for app: String? in [nil, "Editor", "Other"] {
      for title: String? in [nil, "", "Draft", "Notes"] {
        for bundle: String? in [nil, "app.ignored", "app.other"] {
          for manual: Bool? in [nil, false, true] {
            let window = TilingWindowSnapshot(
              id: 1, displayID: nil, subrole: nil, isMinimized: false,
              isMovable: false, isResizable: false, app: app, title: title, bundleID: bundle)
            let expected = WindowRuleActions.resolve(table.rules, for: window)
            var facts = tiler_Facts()
            facts.manual = policy(manual.map { !$0 })
            var d = tiler_Decision()
            let input = table.encode(window)
            requireParity(
              swm_rules(input, input.count, &facts, 1, nil, 0, nil, 0, nil, 0, 0, &d, 1) == 1,
              "rules ABI")
            requireParity(
              d.manage == policy(expected.manage) && table.decode(d.desired) == expected.placement
                && d.floating == flag(manual ?? (expected.manage == false)),
              "rule precedence \(count)")
            count += 1
          }
        }
      }
    }
  }
  return count
}

func checkParsing() -> Int {
  let cases = [
    [], ["manage=yes"], ["manage!=off"], ["manage=off", "app=["], ["manage=off", "app="],
    ["manage=off", "app=A", "app!=B"], ["manage=off", "bundle-id!=a", "bundle-id=b"],
    ["manage=off", "label!=a"], ["manage=off", "unknown=value"], ["manage=off", "label=1"],
    ["manage=off", "manage=on"], ["manage"], ["grid=0:1:0:0:1:1"], ["grid=1:2:3"],
    ["grid=1:1:a:0:1:1"], ["display=0"], ["display=-1"], ["display=next"], ["display=not-a-uuid"],
    ["display=1", "display=2"], ["grid!=1:1:0:0:1:1"], ["app=Finder"], ["space=0"], ["space=next"],
    ["space=1", "display=1"], ["display=11111111-2222-3333-4444-555555555555"],
    ["title=^a!=b$", "manage=off"], ["app!=Éditeur", "space=1"], ["grid=3:2:-1:1:0:1"],
    ["label=docs", "manage=on"], ["space=9223372036854775808"],
  ]
  for args in cases {
    let valid = (try? WindowRule.parse(arguments: args)) != nil
    requireParity((parseFields(args) != nil) == valid, "rule parsing \(args)")
  }
  return cases.count
}
