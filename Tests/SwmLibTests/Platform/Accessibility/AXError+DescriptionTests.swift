import ApplicationServices
import Testing

@testable import SwmLib

@Suite("AXError")
struct AXErrorTests {
  @Test("diagnosticDescription: distinguishes permission and registration errors")
  func diagnosticDescriptionDistinguishesPermissionAndRegistrationErrors() {
    for error in [AXError.apiDisabled, .cannotComplete, .notificationUnsupported] {
      let name =
        switch error {
        case .apiDisabled: "apiDisabled"
        case .cannotComplete: "cannotComplete"
        case .notificationUnsupported: "notificationUnsupported"
        default: ""
        }
      #expect(error.diagnosticDescription == "\(name) (\(error.rawValue))")
    }
    #expect(
      Set([AXError.apiDisabled, .cannotComplete, .notificationUnsupported].map(\.rawValue)).count
        == 3
    )
  }
}
