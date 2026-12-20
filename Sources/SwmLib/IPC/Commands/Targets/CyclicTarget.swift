public enum CyclicTarget: Codable, Equatable, Sendable {
  case index(Int)
  case next
  case previous

  public init?(argument: String) {
    switch argument {
    case "next": self = .next
    case "prev": self = .previous
    default:
      guard let index = Int(oneBasedIndex: argument) else { return nil }
      self = .index(index)
    }
  }

  func element<Element>(in items: [Element], from sourceIndex: Int?) -> Element? {
    switch self {
    case .index(let index):
      return items.element(atOneBasedIndex: index)
    case .next, .previous:
      guard let sourceIndex, items.indices.contains(sourceIndex) else { return nil }
      let offset = self == .next ? 1 : -1
      return items[(sourceIndex + offset + items.count) % items.count]
    }
  }
}
