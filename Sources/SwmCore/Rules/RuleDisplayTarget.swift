import Foundation

package enum RuleDisplayTarget: Equatable {
  case index(Int)
  case uuid(UUID)

  package init?(argument: String) {
    if let index = Int(oneBasedIndex: argument) {
      self = .index(index)
    } else if let uuid = UUID(uuidString: argument) {
      self = .uuid(uuid)
    } else {
      return nil
    }
  }

  package func resolve(in displayIDs: [String]) -> String? {
    switch self {
    case .index(let index):
      return displayIDs.element(atOneBasedIndex: index)
    case .uuid(let uuid):
      return displayIDs.first { UUID(uuidString: $0) == uuid }
    }
  }
}
