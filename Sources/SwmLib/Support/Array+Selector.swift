import SwmCore

extension Array where Element == WindowRule {
  private func index(selector: String) -> Int? {
    if let number = Int(selector) {
      return number > 0 && indices.contains(number - 1) ? number - 1 : nil
    }
    return firstIndex { $0.label == selector }
  }

  mutating func appendUniquelyLabeled(_ rule: WindowRule) throws {
    if let value = rule.label, contains(where: { $0.label == value }) {
      throw IPCCommandError.invalidRequest("rule label already exists: \(value)")
    }
    append(rule)
  }

  mutating func remove(selector: String) throws {
    guard let index = index(selector: selector) else {
      throw IPCCommandError.invalidRequest("rule not found: \(selector)")
    }
    remove(at: index)
  }
}
