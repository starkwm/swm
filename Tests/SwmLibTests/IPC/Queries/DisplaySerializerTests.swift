import AppKit
import Testing

@testable import SwmLib

@Suite("DisplaySerializer")
struct DisplaySerializerTests {
  @Test("all: maps shared Spaces to every screen", arguments: ["Main", "MAIN"])
  @MainActor
  func allMapsSharedSpacesToEveryScreen(sharedDisplayID: String) {
    let snapshot = QuerySnapshot(
      windows: Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil))
    snapshot.arrangedScreens = [QueryTestScreen(), QueryTestScreen()]
    snapshot.displaySpaces = [sharedDisplayID: [1, 3, 4, 5, 6]]
    snapshot.spaces = [1, 3, 4, 5, 6].map { Space(id: $0, type: .normal) }
    snapshot.activeSpaceID = 5
    snapshot.currentSpaceByScreenID = ["": 5, sharedDisplayID: 5]

    let displays = DisplaySerializer.all(snapshot: snapshot)

    #expect(displays.map(\.index) == [1, 2])
    #expect(displays.allSatisfy { $0.spaces == [1, 2, 3, 4, 5] })
    #expect(displays.allSatisfy { $0.hasFocus })
  }

  @Test("all: retains screens while display Spaces are unavailable")
  @MainActor
  func allRetainsScreensWhileDisplaySpacesAreUnavailable() {
    let snapshot = QuerySnapshot(
      windows: Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil))
    snapshot.arrangedScreens = [QueryTestScreen(), QueryTestScreen()]
    snapshot.displaySpaces = ["disconnected-display": [10]]
    snapshot.spaces = [Space(id: 10, type: .normal)]
    snapshot.activeSpaceID = 10
    snapshot.currentSpaceByScreenID = [:]

    let displays = DisplaySerializer.all(snapshot: snapshot)

    #expect(displays.map(\.index) == [1, 2])
    #expect(displays.allSatisfy { $0.spaces.isEmpty })
    #expect(displays.allSatisfy { !$0.hasFocus })

    snapshot.displaySpaces = ["": [10]]
    snapshot.currentSpaceByScreenID = ["": 10]

    let resolvedDisplays = DisplaySerializer.all(snapshot: snapshot)

    #expect(resolvedDisplays.map(\.index) == [1, 2])
    #expect(resolvedDisplays.allSatisfy { $0.spaces == [1] })
    #expect(resolvedDisplays.allSatisfy { $0.hasFocus })
  }

  @Test("all: merges Spaces of display identifiers that differ only by case")
  @MainActor
  func allMergesSpacesOfDisplayIdentifiersThatDifferOnlyByCase() {
    let snapshot = QuerySnapshot(
      windows: Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil))
    snapshot.arrangedScreens = [QueryTestScreen()]
    snapshot.displaySpaces = ["Main": [1], "main": [2]]
    snapshot.spaces = [1, 2, 3].map { Space(id: $0, type: .normal) }
    snapshot.activeSpaceID = 1
    snapshot.currentSpaceByScreenID = ["": 1]

    let displays = DisplaySerializer.all(snapshot: snapshot)

    #expect(displays.map(\.spaces) == [[1, 2]])
  }

  @Test("encode: uses kebab-case keys")
  func encodeUsesKebabCaseKeys() throws {
    let display = DisplaySerializer(
      id: 1,
      uuid: "display-uuid",
      index: 1,
      frame: FrameSerializer(.zero),
      spaces: [1],
      hasFocus: true
    )

    let object = try encodedObject(display)
    let spaces = try #require(object["spaces"] as? [Int])

    #expect(object["has-focus"] as? Bool == true)
    #expect(object["id"] as? Int == 1)
    #expect(object["uuid"] as? String == "display-uuid")
    #expect(spaces == [1])
  }
}
