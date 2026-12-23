import Foundation

// The daemon always maintains the authoritative Swift model for queries.
// Only one set of effects is returned, even for reentrant callbacks.
package struct CheckedBackend {
  private var machine: NativeMachine?
  package private(set) var accepted = 0
  package private(set) var fellBack = false

  package init(activeSpaceID: UInt64?, enabled: Bool) {
    if enabled {
      machine = NativeMachine(activeSpaceID: activeSpaceID)
    }
  }

  package mutating func update(_ input: TilingInput, reference: TilingUpdate) -> TilingUpdate {
    guard machine != nil else { return reference }
    guard blood_thread_enter() == 0 else { return disable(reference) }
    defer { blood_thread_leave() }
    let candidate = machine!.update(input)
    guard !machine!.unsupported, ordered(candidate) == ordered(reference) else {
      return disable(reference)
    }
    accepted += 1
    return candidate
  }

  private mutating func disable(_ reference: TilingUpdate) -> TilingUpdate {
    machine = nil
    fellBack = true
    FileHandle.standardError.write(
      Data("swm: Blood comparison failed after \(accepted) inputs, reverting to Swift\n".utf8))
    return reference
  }
}
