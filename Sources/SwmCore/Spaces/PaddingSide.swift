public enum PaddingSide: String, CaseIterable, Codable, Sendable {
  case top
  case bottom
  case left
  case right
}

extension SpacePadding {
  package subscript(side: PaddingSide) -> Int {
    get {
      switch side {
      case .top: top
      case .bottom: bottom
      case .left: left
      case .right: right
      }
    }
    set {
      switch side {
      case .top: top = newValue
      case .bottom: bottom = newValue
      case .left: left = newValue
      case .right: right = newValue
      }
    }
  }
}
