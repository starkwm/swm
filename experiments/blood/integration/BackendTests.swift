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

  @Test func independentCopiesRetainTheirOwnHistory() {
    var original = ShellBackend(activeSpaceID: 1, mode: "blood")
    _ = original.update(.activeSpaceChanged(2))
    var copy = original
    for id in 3...100 {
      _ = original.update(.activeSpaceChanged(UInt64(id)))
    }
    #expect(copy.activeSpace.current == 2)
    #expect(copy.activeSpace.last == 1)
    _ = copy.update(.activeSpaceChanged(200))
    #expect(copy.activeSpace.last == 2)
    #expect(original.activeSpace.current == 100)
    #expect(original.activeSpace.last == 99)
  }

  @Test func layoutEditsDetachFromSharedStorage() {
    var original = ShellBackend(activeSpaceID: 10, mode: "blood")
    _ = original.update(.command(.setLayout(.master, spaceID: nil)))
    var copy = original
    _ = original.update(.command(.setLayout(.dwindle, spaceID: nil)))
    #expect(copy.defaults.selection == .master)
    _ = copy.update(.command(.setLayout(.monocle, spaceID: nil)))
    #expect(copy.defaults.selection == .monocle)
    #expect(original.defaults.selection == .dwindle)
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
