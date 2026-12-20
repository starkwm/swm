public enum NumericChange<Value> {
  case absolute(Value)

  case relative(Value)
}

extension NumericChange: Equatable where Value: Equatable {}
extension NumericChange: Codable where Value: Codable {}
extension NumericChange: Sendable where Value: Sendable {}
