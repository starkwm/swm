import Foundation

struct TextFilter {
  let inverted: Bool

  private let regex: NSRegularExpression

  init(pattern: String, inverted: Bool = false) throws {
    regex = try NSRegularExpression(pattern: pattern)
    self.inverted = inverted
  }

  func matches(_ value: String?) -> Bool {
    guard let value else { return false }

    let range = NSRange(value.startIndex..<value.endIndex, in: value)
    let matched = regex.firstMatch(in: value, range: range) != nil

    return inverted ? !matched : matched
  }
}
