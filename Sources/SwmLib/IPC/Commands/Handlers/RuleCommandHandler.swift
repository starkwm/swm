import SwmCore

@MainActor
struct RuleCommandHandler {
  let tiling: Tiling

  var reload: ConfigReload?

  func dispatch(_ request: IPCRequest, command: IPCCommand.Rule) -> IPCResponse {
    IPCCommandError.catching(id: request.id) {
      let staging = reload?.staging(for: request)
      switch command {
      case .add(let arguments):
        let rule: WindowRule
        do {
          rule = try WindowRule.parse(arguments: arguments)
        } catch let error as WindowRuleError {
          throw IPCCommandError.invalidRequest(error.message)
        }
        if let staging {
          try staging.addRule(rule)
        } else {
          var rules = tiling.rules
          try rules.appendUniquelyLabeled(rule)
          tiling.send(.setRules(rules))
        }
      case .remove(let selector):
        if let staging {
          try staging.removeRule(selector: selector)
        } else {
          var rules = tiling.rules
          try rules.remove(selector: selector)
          tiling.send(.setRules(rules))
        }
      case .clear:
        if let staging { staging.removeAllRules() } else { tiling.send(.setRules([])) }
      case .list:
        return try .json(
          id: request.id,
          payload: (staging?.rules ?? tiling.rules).enumerated().map {
            IndexedRule(index: $0.offset + 1, rule: $0.element)
          }
        )
      }
      return .acknowledged(id: request.id)
    }
  }
}

private struct IndexedRule: Encodable {
  let index: Int
  let rule: WindowRule
}
