import CoreGraphics
import Testing

@testable import SwmCore

@MainActor
@Suite("WindowRule")
struct WindowRuleTests {
  @Test(
    "parse: rejects malformed matching and management arguments",
    arguments: [
      [], ["manage=yes"], ["manage!=off"], ["manage=off", "app=["],
      ["manage=off", "app="], ["manage=off", "app=A", "app!=B"],
      ["manage=off", "bundle-id!=a", "bundle-id=b"], ["manage=off", "label!=a"],
      ["manage=off", "unknown=value"], ["manage=off", "label=1"],
      ["manage=off", "manage=on"], ["manage"],
    ]
  )
  func parseRejectsMalformedMatchingAndManagementArguments(arguments: [String]) {
    #expect(throws: WindowRuleError.self) { try WindowRule.parse(arguments: arguments) }
  }

  @Test("parse: lists accepted keys for an unknown key")
  func parseListsAcceptedKeysForAnUnknownKey() {
    let error = #expect(throws: WindowRuleError.self) {
      try WindowRule.parse(arguments: ["manage=off", "application=Finder"])
    }
    #expect(
      error?.message
        == "invalid rule argument: application=Finder; expected key=value with one of label, app,"
        + " app!, title, title!, bundle-id, bundle-id!, manage, grid, display, space"
    )
  }

  @Test(
    "parse: rejects invalid placement arguments",
    arguments: [
      ["grid=0:1:0:0:1:1"], ["grid=1:2:3"], ["grid=1:1:a:0:1:1"],
      ["display=0"], ["display=-1"], ["display=next"], ["display=not-a-uuid"],
      ["display=1", "display=2"], ["grid!=1:1:0:0:1:1"], ["app=Finder"],
      ["space=0"], ["space=next"], ["space=1", "display=1"],
    ]
  )
  func parseRejectsInvalidPlacementArguments(arguments: [String]) {
    #expect(throws: WindowRuleError.self) { try WindowRule.parse(arguments: arguments) }
  }

  @Test(
    "matches: unavailable and empty titles are distinct",
    arguments: ["title=^$", "title!=^Secret$"])
  func matchesDistinguishesUnavailableAndEmptyTitles(filter: String) throws {
    let rule = try WindowRule.parse(arguments: [filter, "manage=off"])
    #expect(!rule.matches(WindowRuleIdentity(app: nil, title: nil, bundleID: nil)))
    var untitled = window(id: 1)
    untitled.title = ""
    #expect(rule.matches(untitled))
  }

  @Test("matches: combines parsed filters and rejects missing identity")
  func matchesCombinesParsedFiltersAndRejectsMissingIdentity() throws {
    var candidate = window(id: 1)
    candidate.app = "Finder"
    candidate.title = "a!=b"
    candidate.bundleID = "com.apple.finder"
    let rule = try WindowRule.parse(arguments: [
      "app=^Finder$", "title=^a!=b$", "bundle-id=com.apple.finder", "manage=off",
    ])
    #expect(rule.matches(candidate))
    candidate.bundleID = "other"
    #expect(!rule.matches(candidate))
    let inverted = try WindowRule.parse(arguments: ["app!=^Finder$", "manage=off"])
    #expect(!inverted.matches(candidate))
    candidate.app = "Safari"
    #expect(inverted.matches(candidate))
    candidate.app = nil
    #expect(!inverted.matches(candidate))
    let otherApps = try WindowRule.parse(arguments: ["bundle-id!=com.apple.finder", "manage=off"])
    #expect(otherApps.matches(candidate))
    candidate.bundleID = "com.apple.finder"
    #expect(!otherApps.matches(candidate))
    candidate.bundleID = nil
    #expect(!otherApps.matches(candidate))
  }
}
