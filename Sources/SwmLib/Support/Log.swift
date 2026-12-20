import Foundation
import SwmCore

private let logLevelColumnWidth = LogLevel.allCases.map(\.label.count).max()! + 2
private let logConfiguration = LogConfiguration()

public func setMinimumLogLevel(_ level: LogLevel) {
  logConfiguration.setMinimumLevel(level)
}

func log(_ message: @autoclosure () -> String, level: LogLevel = .debug) {
  guard level >= logConfiguration.minimumLevel() else { return }

  let label = "[\(level.label)]".padding(
    toLength: logLevelColumnWidth,
    withPad: " ",
    startingAt: 0
  )
  let text = "\(Date().ISO8601Format()) \(label) \(message())\n"
  fputs(text, stderr)
  fflush(stderr)
}

private final class LogConfiguration: @unchecked Sendable {
  private let lock = NSLock()
  private var level = LogLevel.info

  func setMinimumLevel(_ level: LogLevel) {
    lock.withLock {
      self.level = level
    }
  }

  func minimumLevel() -> LogLevel {
    lock.withLock {
      level
    }
  }
}
