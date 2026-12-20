import Foundation

package struct TextFilter {
  package let inverted: Bool

  private let regex: NSRegularExpression

  package init(pattern: String, inverted: Bool = false) throws {
    regex = try NSRegularExpression(pattern: pattern)
    self.inverted = inverted
  }

  package func matches(_ value: String?) -> Bool {
    guard let value else { return false }

    let range = NSRange(value.startIndex..<value.endIndex, in: value)
    let matched = regex.firstMatch(in: value, range: range) != nil

    return inverted ? !matched : matched
  }
}
