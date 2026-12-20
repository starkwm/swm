import Foundation

/// Dispatches runtime events to the lifecycle handlers on the main queue.
public final class Events: Sendable, EventSink {
  @MainActor
  private var dependencies: EventDependencies?

  private let handleEvent: (@MainActor @Sendable (RuntimeEvent) -> Void)?

  public init() {
    handleEvent = nil
  }

  init(handleEvent: @escaping @MainActor @Sendable (RuntimeEvent) -> Void) {
    self.handleEvent = handleEvent
  }

  @MainActor
  public func configure(
    workspace: Workspace,
    processes: Processes,
    windows: Windows,
    displays: Displays,
    tiling: Tiling
  ) {
    dependencies = EventDependencies(
      workspace: workspace,
      processes: processes,
      windows: windows,
      displays: displays,
      tiling: tiling
    )
  }

  nonisolated func post(_ event: RuntimeEvent) {
    DispatchQueue.main.async {
      if let handleEvent = self.handleEvent {
        handleEvent(event)
      } else {
        self.handle(event)
      }
    }
  }

  @MainActor
  func handle(_ event: RuntimeEvent) {
    guard let dependencies else {
      preconditionFailure("Events must be configured before handling events")
    }

    dispatch(event, dependencies: dependencies)
  }

  @MainActor
  private func dispatch(_ event: RuntimeEvent, dependencies: EventDependencies) {
    switch event {
    case .application(let event):
      ApplicationLifecycleHandler(
        workspace: dependencies.workspace,
        processes: dependencies.processes,
        windows: dependencies.windows,
        tiling: dependencies.tiling,
        postEvent: { [weak self] in self?.post($0) }
      ).handle(event)

    case .window(let event):
      WindowLifecycleHandler(
        windows: dependencies.windows,
        tiling: dependencies.tiling
      ).handle(event)

    case .space(let event):
      SpaceLifecycleHandler(

        windows: dependencies.windows,
        tiling: dependencies.tiling
      ).handle(event)

    case .display(let event):
      DisplayLifecycleHandler(
        displays: dependencies.displays,
        tiling: dependencies.tiling
      ).handle(event)
    }
  }
}

private struct EventDependencies {
  let workspace: Workspace
  let processes: Processes
  let windows: Windows
  let displays: Displays
  let tiling: Tiling
}
