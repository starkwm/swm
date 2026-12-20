/// A rule argument that cannot be parsed into a ``WindowRule``.
struct WindowRuleError: Error, Equatable, CustomStringConvertible {
  let message: String

  var description: String {
    message
  }
}
