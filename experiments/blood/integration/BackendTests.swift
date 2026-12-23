import Testing

@testable import SwmCore

@Suite("Experimental tiling backend")
struct BackendTests {
  @Test func shellSelectsOneAuthority() {
    for mode: String? in [nil, "swift", "unknown", "blood", "checked"] {
      var model = ShellBackend(activeSpaceID: 10, mode: mode)
      #expect(model.usesSwiftModel == (mode != "blood"))
      #expect(model.activeSpace.current == 10)
      _ = model.update(.activeSpaceChanged(11))
      #expect(model.activeSpace.current == 11)
      #expect(model.activeSpace.last == 10)
      #expect(model.checkedInputs == (mode == "checked" ? 1 : 0))
      #expect(!model.fellBack)
    }
  }

  @Test func defaultUsesSwift() {
    var backend = CheckedBackend(activeSpaceID: nil, enabled: false)
    let reference = TilingUpdate(effects: [.readMembership])
    #expect(backend.update(.activeSpaceChanged(11), reference: reference) == reference)
    #expect(backend.accepted == 0 && !backend.fellBack)
  }

  @Test func mismatchDisablesBloodBeforeReturningEffects() {
    var backend = CheckedBackend(activeSpaceID: 10, enabled: true)
    let input = TilingInput.command(.cancelAnimations)
    let match = TilingUpdate(effects: [.cancelAllAnimations])
    let mismatch = TilingUpdate(result: .ignored)
    #expect(backend.update(input, reference: match) == match)
    #expect(backend.accepted == 1)
    #expect(backend.update(input, reference: mismatch) == mismatch)
    #expect(backend.fellBack)
    #expect(backend.update(input, reference: match) == match)
    #expect(backend.accepted == 1)
  }
}
