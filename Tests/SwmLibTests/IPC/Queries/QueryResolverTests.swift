import Foundation
import Testing

@testable import SwmLib

@Suite("QueryResolver")
@MainActor
struct QueryResolverTests {
  @Test("displays: resolves display selectors")
  func displaysResolvesDisplaySelectors() throws {
    let resolver = queryResolver()

    #expect(try many(resolver.displays(for: .none)).map(\.index) == [1, 2])
    #expect(try one(resolver.displays(for: .display(nil)))?.index == 1)
    #expect(try one(resolver.displays(for: .display(2)))?.index == 2)
    #expect(try one(resolver.displays(for: .space(nil)))?.index == 1)
    #expect(try one(resolver.displays(for: .space(2)))?.index == 2)
    #expect(try one(resolver.displays(for: .window(nil)))?.index == 1)
    #expect(try one(resolver.displays(for: .window(200)))?.index == 2)
  }

  @Test("spaces: resolves space selectors")
  func spacesResolvesSpaceSelectors() throws {
    let resolver = queryResolver()

    #expect(try many(resolver.spaces(for: .none)).map(\.index) == [1, 2])
    #expect(try many(resolver.spaces(for: .display(nil))).map(\.index) == [1])
    #expect(try many(resolver.spaces(for: .display(2))).map(\.index) == [2])
    #expect(try one(resolver.spaces(for: .space(nil)))?.index == 1)
    #expect(try one(resolver.spaces(for: .space(2)))?.index == 2)
    #expect(try one(resolver.spaces(for: .window(nil)))?.index == 1)
    #expect(try one(resolver.spaces(for: .window(200)))?.index == 2)
  }

  @Test("spaces: resolves shared spaces by display")
  func spacesResolvesSharedSpacesByDisplay() throws {
    let resolver = queryResolver(shared: true)

    #expect(try many(resolver.spaces(for: .display(1))).map(\.index) == [1])
    #expect(try many(resolver.spaces(for: .display(2))).map(\.index) == [1])
  }

  @Test("windows: loads only required snapshots")
  func windowsLoadsOnlyRequiredSnapshots() throws {
    var loaded = [String]()
    let resolver = QueryResolver(
      displayProvider: {
        loaded.append("displays")
        return []
      },
      spaceProvider: {
        loaded.append("spaces")
        return []
      },
      windowProvider: {
        loaded.append("windows")
        return []
      }
    )

    _ = try many(resolver.windows(for: .none))

    #expect(loaded == ["windows"])
  }

  @Test("windows: resolves window selectors")
  func windowsResolvesWindowSelectors() throws {
    let resolver = queryResolver()

    #expect(try many(resolver.windows(for: .none)).map(\.id) == [100, 200])
    #expect(try many(resolver.windows(for: .display(nil))).map(\.id) == [100])
    #expect(try many(resolver.windows(for: .display(2))).map(\.id) == [200])
    #expect(try many(resolver.windows(for: .space(nil))).map(\.id) == [100])
    #expect(try many(resolver.windows(for: .space(2))).map(\.id) == [200])
    #expect(try one(resolver.windows(for: .window(nil)))?.id == 100)
    #expect(try one(resolver.windows(for: .window(200)))?.id == 200)
    #expect(try one(resolver.windows(for: .window(999))) == nil)
  }

  @Test("dispatch: unknown focus still permits an explicit window lookup")
  func explicitWindowWithoutFocus() throws {
    let resolver = QueryResolver(
      displayProvider: { [] }, spaceProvider: { [] },
      windowProvider: { [window(id: 42, display: 11, space: 1, hasFocus: nil)] })
    let handler = QueryCommandHandler(resolver: resolver)
    let focused = handler.dispatch(id: "focus", kind: .windows, selection: .window(nil))
    #expect(focused == .success(id: "focus", message: "null"))
    let selected = handler.dispatch(id: "id", kind: .windows, selection: .window(42))
    try #require(selected.ok && selected.id == "id")
    let object = try #require(
      JSONSerialization.jsonObject(with: Data(selected.message.utf8)) as? [String: Any])
    #expect(object["id"] as? Int == 42)
    #expect(object["has-focus"] is NSNull)
  }

  @Test("dispatch: display queries select one object and Space lists stay arrays")
  func displayAndSpaceResponses() throws {
    let handler = QueryCommandHandler(resolver: queryResolver())
    let display = handler.dispatch(id: "display", kind: .displays, selection: .space(2))
    let object = try #require(
      JSONSerialization.jsonObject(with: Data(display.message.utf8)) as? [String: Any])
    #expect(object["id"] as? Int == 22)
    let spaces = handler.dispatch(id: "spaces", kind: .spaces, selection: .display(2))
    let list = try #require(
      JSONSerialization.jsonObject(with: Data(spaces.message.utf8)) as? [[String: Any]])
    #expect(list.map { $0["id"] as? Int } == [20])
    let empty = handler.dispatch(id: "missing", kind: .spaces, selection: .display(3))
    #expect(empty == .success(id: "missing", message: "[]"))
  }

  private func queryResolver(shared: Bool = false) -> QueryResolver {
    QueryResolver(
      displayProvider: {
        [
          display(index: 1, id: 11, uuid: "display-a", hasFocus: true),
          display(index: 2, id: 22, uuid: "display-b", hasFocus: false, space: shared ? 1 : 2),
        ]
      },
      spaceProvider: {
        if shared { return [space(index: 1, id: 10, displays: [11, 22], hasFocus: true)] }
        return [
          space(index: 1, id: 10, displays: [11], hasFocus: true),
          space(index: 2, id: 20, displays: [22], hasFocus: false),
        ]
      },
      windowProvider: {
        [
          window(id: 100, display: 11, space: 1, hasFocus: true),
          window(id: 200, display: 22, space: shared ? 1 : 2, hasFocus: false),
        ]
      }
    )
  }

  private func display(index: Int, id: UInt32, uuid: String, hasFocus: Bool, space: Int = 1)
    -> DisplaySerializer
  {
    DisplaySerializer(
      id: id,
      uuid: uuid,
      index: index,
      frame: FrameSerializer(.zero),
      spaces: [space],
      hasFocus: hasFocus
    )
  }

  private func space(
    index: Int,
    id: UInt64,
    displays: [UInt32],
    hasFocus: Bool
  ) -> SpaceSerializer {
    SpaceSerializer(
      id: id,
      index: index,
      type: "normal",
      displays: displays,
      windows: [],
      hasFocus: hasFocus,
      isVisible: hasFocus,
      isNativeFullscreen: false
    )
  }

  private func window(id: UInt32, display: UInt32, space: Int, hasFocus: Bool?) -> WindowSerializer
  {
    WindowSerializer(
      id: id,
      pid: nil,
      app: nil,
      title: nil,
      frame: nil,
      role: nil,
      subrole: nil,
      display: display,
      space: space,
      layer: nil,
      canMove: nil,
      canResize: nil,
      hasFocus: hasFocus,
      hasAXReference: false,
      isNativeFullscreen: false,
      isVisible: false,
      isMinimized: false,
      tiling: nil
    )
  }

  private func many<T>(_ result: QueryResult<T>) throws -> [T] {
    switch result {
    case .many(let values):
      values
    case .one:
      try #require(nil)
    }
  }

  private func one<T>(_ result: QueryResult<T>) throws -> T? {
    switch result {
    case .many:
      try #require(nil)
    case .one(let value):
      value
    }
  }
}
