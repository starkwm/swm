import CoreGraphics
import Testing

@testable import SwmLib

@Suite("WindowCommandHandler")
@MainActor
struct WindowCommandHandlerTests {
  @Test("dispatch: rejects missing numeric single-target action target")
  func dispatchRejectsMissingNumericSingleTargetActionTarget() async {
    let handler = handler()
    let commands: [IPCCommand.Window] = [
      .focus(.selected(.id(42))),
      .warp(.selected(.id(42))),
      .minimize(.id(42)),
      .unminimize(.id(42)),
    ]

    for command in commands {
      let response = await handler.dispatch(id: "request-id", command: command)

      #expect(response.ok == false)
      #expect(response.errorCode == .invalidRequest)
      #expect(response.message == "window not found: 42")
    }
  }

  @Test("dispatch: rejects warp when no recent window exists")
  func dispatchRejectsWarpWhenNoRecentWindowExists() async {
    let response = await handler().dispatch(id: "request-id", command: .warp(.selected(.recent)))

    #expect(response.ok == false)
    #expect(response.errorCode == .invalidRequest)
    #expect(response.message == "no recent window")
  }

  @Test(
    "dispatch: rejects an absolute resize to a zero or negative size",
    arguments: [IntPair(0, 100), IntPair(100, 0), IntPair(-1, 100)]
  )
  func dispatchRejectsAnAbsoluteResizeToAZeroOrNegativeSize(size: IntPair) async {
    let response = await handler().dispatch(
      id: "request-id",
      command: .resize(.focused, .absolute(size))
    )

    #expect(response.ok == false)
    #expect(response.errorCode == .invalidRequest)
    #expect(response.message == "window size must be positive: \(size.first)x\(size.second)")
  }

  @Test("dispatch: relative resizes must leave both dimensions positive")
  func relativeResizeRequiresPositiveDimensions() async {
    let app = AnimationTestApp(processID: 1)
    let reconciler = makeTestReconciler(app)
    reconciler.animationDuration = 1
    let handler = handler(reconciler: reconciler)
    handler.windows.windowsByID[1] = Window(id: 1)
    for delta in [IntPair(-100, 0), IntPair(-150, 0), IntPair(0, -101)] {
      let result = await handler.dispatch(id: "resize", command: .resize(.id(1), .relative(delta)))
      #expect(result.errorCode == .invalidRequest)
      #expect(handler.tiling.destinationFrame(for: 1) == animationFrame(0))
    }
    let valid = await handler.dispatch(
      id: "resize", command: .resize(.id(1), .relative(IntPair(-99, -99))))
    #expect(valid.ok)
    #expect(handler.tiling.destinationFrame(for: 1)?.size.width == 1)
  }

  @Test("dispatch: resolves window selectors before attempting a Space move")
  func dispatchResolvesWindowSelectorsBeforeAttemptingASpaceMove() async {
    let handler = handler()

    let zero = await handler.dispatch(id: "request-id", command: .space(.id(0), .next))
    let missing = await handler.dispatch(id: "request-id", command: .space(.id(42), .index(1)))

    #expect(zero.message == "invalid window selector: 0")
    #expect(missing.message == "window not found: 42")
  }

  @Test("dispatch: relative moves and resizes accumulate before the animation finishes")
  func relativeGeometryAccumulates() async throws {
    let app = AnimationTestApp(processID: 1)
    let reconciler = makeTestReconciler(app)
    reconciler.animationDuration = 1
    let handler = handler(reconciler: reconciler)
    handler.windows.windowsByID[1] = Window(id: 1)
    let commands: [IPCCommand.Window] = [
      .move(.id(1), .relative(IntPair(30, -10))),
      .resize(.id(1), .relative(IntPair(25, -30))),
      .move(.id(1), .relative(IntPair(-10, 5))),
      .resize(.id(1), .relative(IntPair(-5, 10))),
    ]
    for command in commands {
      let response = await handler.dispatch(id: "geometry", command: command)
      try #require(response == .acknowledged(id: "geometry"))
    }
    reconciler.animationDuration = 0
    try await waitForAnimation { app.frame == CGRect(x: 20, y: -5, width: 120, height: 80) }
  }

  @Test("dispatch: master actions affect the selected window and reject incompatible commands")
  func masterActions() async {
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)], memberships: [1: [10], 2: [10]])
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    let windows = Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil)
    windows.windowsByID[2] = Window(id: 2)
    let handler = WindowCommandHandler(windows: windows, tiling: tiling)

    let swap = await handler.dispatch(id: "swap", command: .swapWithMaster(.id(2)))
    #expect(swap == .acknowledged(id: "swap"))
    #expect(tiling.layoutPlan(for: layoutID(10))?[2] == CGRect(x: 0, y: 0, width: 500, height: 800))
    let split = await handler.dispatch(id: "split", command: .toggleSplit(.id(2)))
    #expect(split.errorCode == .invalidRequest)
    let move = await handler.dispatch(id: "move", command: .move(.id(2), .relative(IntPair(1, 1))))
    #expect(move.message == "window is tiled: 2")

    let floated = await handler.dispatch(id: "float", command: .layout(.id(2), .float))
    #expect(floated == .success(id: "float", message: "float"))
    #expect(
      tiling.layoutPlan(for: layoutID(10)) == [1: CGRect(x: 0, y: 0, width: 1000, height: 800)])
  }

  @Test("space: moves the window through the platform and retiles the Space it left")
  func spaceMovesTheWindowThroughThePlatformAndRetilesTheSpaceItLeft() async {
    var memberships: [CGWindowID: Set<UInt64>] = [1: [10], 2: [10]]
    var moves = [CGWindowID: WindowSpaceTarget]()
    let platform = makeFakePlatform(
      windows: { [window(id: 1), window(id: 2)] },
      memberships: { memberships }
    )
    platform.windowSpaceMove = { windowID, target in
      moves[windowID] = target
      memberships[windowID] = [11]
      return 11
    }
    let tiling = Tiling(platform: platform.platform())
    tiling.initialize()
    tiling.setLayout(.master, for: 10)
    let windows = Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil)
    windows.windowsByID[2] = Window(id: 2)
    let handler = WindowCommandHandler(windows: windows, tiling: tiling)

    let response = await handler.dispatch(id: "space", command: .space(.id(2), .next))

    #expect(response == .acknowledged(id: "space"))
    #expect(moves == [2: .next])
    #expect(
      tiling.layoutPlan(for: layoutID(10)) == [1: CGRect(x: 0, y: 0, width: 1000, height: 800)])
  }

  private func handler(
    reconciler: WindowFrameReconciler? = nil
  ) -> WindowCommandHandler {
    return WindowCommandHandler(
      windows: Windows(workspace: Workspace(events: IgnoredEvents()), focusedWindowID: nil),
      tiling: Tiling(
        platform: FakePlatform(
          snapshot: { TilingReconciliationSnapshot(windows: [], topology: nil) }
        ).platform(frames: reconciler)
      )
    )
  }
}
