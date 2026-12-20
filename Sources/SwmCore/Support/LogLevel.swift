public enum LogLevel: String, CaseIterable, Comparable, Sendable {
  case debug

  case info

  case warn

  case error

  public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
    lhs.priority < rhs.priority
  }

  package var label: String {
    rawValue.uppercased()
  }

  private var priority: Int {
    switch self {
    case .debug:
      0
    case .info:
      1
    case .warn:
      2
    case .error:
      3
    }
  }
}
