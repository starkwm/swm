import Foundation

package struct WindowRule: Encodable, Equatable {
  package static let keys = [
    "label", "app", "title", "bundle-id", "manage", "grid", "display", "space",
  ]

  package static let invertibleKeys: Set = ["app", "title", "bundle-id"]

  package static func parse(arguments: [String]) throws -> WindowRule {
    var values = [String: String]()
    for argument in arguments {
      guard let item = KeyValueArgument(argument) else {
        throw WindowRuleError(message: "invalid rule argument: \(argument)")
      }
      guard keys.contains(item.key), !item.inverted || invertibleKeys.contains(item.key) else {
        let accepted = keys.flatMap { invertibleKeys.contains($0) ? [$0, $0 + "!"] : [$0] }
        throw WindowRuleError(
          message:
            "invalid rule argument: \(argument); expected key=value with one of "
            + accepted.joined(separator: ", ")
        )
      }
      guard values[item.key] == nil, values[item.key + "!"] == nil else {
        throw WindowRuleError(message: "duplicate rule argument: \(item.key)")
      }
      values[item.rawKey] = item.value
    }
    if let manage = values["manage"], !["on", "off"].contains(manage) {
      throw WindowRuleError(message: "invalid rule manage value: \(manage)")
    }
    guard ["manage", "grid", "display", "space"].contains(where: { values[$0] != nil }) else {
      throw WindowRuleError(message: "rule requires manage, grid, display, or space")
    }
    guard values["display"] == nil || values["space"] == nil else {
      throw WindowRuleError(message: "rule accepts display or space, not both")
    }
    if let label = values["label"], Int(label) != nil {
      throw WindowRuleError(message: "rule label must not be an integer")
    }
    return try WindowRule(values: values)
  }

  private static func textFilter(key: String, in values: [String: String]) throws -> TextFilter? {
    if let pattern = values[key] { return try TextFilter(pattern: pattern) }
    if let pattern = values[key + "!"] { return try TextFilter(pattern: pattern, inverted: true) }
    return nil
  }

  package let label: String?
  package let manage: Bool?
  package let grid: WindowGrid?
  package let display: RuleDisplayTarget?
  package let space: Int?
  private let values: [String: String]
  private let bundleID: String?
  private let bundleIDInverted: Bool
  private let app: TextFilter?
  private let title: TextFilter?

  private init(values: [String: String]) throws {
    self.values = values
    self.label = values["label"]
    self.manage = values["manage"].map { $0 == "on" }
    if let value = values["grid"] {
      guard let grid = WindowGrid(argument: value) else {
        throw WindowRuleError(message: "invalid rule grid: \(value)")
      }
      self.grid = grid
    } else {
      grid = nil
    }
    if let value = values["display"] {
      guard let display = RuleDisplayTarget(argument: value) else {
        throw WindowRuleError(message: "invalid rule display: \(value)")
      }
      self.display = display
    } else {
      display = nil
    }
    if let value = values["space"] {
      guard let space = Int(value), space > 0 else {
        throw WindowRuleError(message: "invalid rule space: \(value)")
      }
      self.space = space
    } else {
      space = nil
    }
    self.bundleID = values["bundle-id"] ?? values["bundle-id!"]
    self.bundleIDInverted = values["bundle-id!"] != nil
    do {
      app = try Self.textFilter(key: "app", in: values)
      title = try Self.textFilter(key: "title", in: values)
    } catch {
      throw WindowRuleError(message: "invalid rule regex: \(error.localizedDescription)")
    }
  }

  package var filtersTitle: Bool { title != nil }

  package func matches(_ window: some WindowRuleSubject) -> Bool {
    matches(bundleID, exactly: window.bundleID, inverted: bundleIDInverted)
      && app?.matches(window.app) != false
      && title?.matches(window.title) != false
  }

  /// Rules are equal when they were parsed from the same arguments.
  package static func == (lhs: WindowRule, rhs: WindowRule) -> Bool {
    lhs.values == rhs.values
  }

  package func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(values)
  }

  private func matches(_ expected: String?, exactly value: String?, inverted: Bool) -> Bool {
    guard let expected else { return true }
    guard let value else { return false }
    return (value == expected) != inverted
  }
}

package protocol WindowRuleSubject {
  var app: String? { get }
  var title: String? { get }
  var bundleID: String? { get }
}

extension TilingWindowSnapshot: WindowRuleSubject {}

package struct WindowRuleIdentity: WindowRuleSubject, Equatable {
  package let app: String?
  package let title: String?
  package let bundleID: String?

  package init(app: String?, title: String?, bundleID: String?) {
    self.app = app
    self.title = title
    self.bundleID = bundleID
  }
}
