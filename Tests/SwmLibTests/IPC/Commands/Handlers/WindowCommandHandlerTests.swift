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

  private func handler(
    reconciler: WindowFrameReconciler? = nil
  ) -> WindowCommandHandler {
    let spaces = Spaces(activeSpaceID: nil)
    return WindowCommandHandler(
      windows: Windows(workspace: Workspace(), focusedWindowID: nil),
      spaces: spaces,
      tiling: Tiling(
        snapshot: { TilingReconciliationSnapshot(windows: [], topology: nil) }, spaces: spaces,
        frameReconciler: reconciler)
    )
  }
}
