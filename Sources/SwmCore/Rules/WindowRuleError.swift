/// A rule argument that cannot be parsed into a ``WindowRule``.
package struct WindowRuleError: Error, Equatable, CustomStringConvertible {
  package let message: String

  package var description: String {
    message
  }
}
