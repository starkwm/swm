import SwmCore

@MainActor
struct IPCCommandDispatcher {
  private let windows: Windows
  private let displays: Displays
  private let tiling: Tiling
  private let reload: ConfigReload
  private let activateSpace: (Int) async throws -> Void

  init(
    windows: Windows,
    displays: Displays,
    tiling: Tiling,
    reload: ConfigReload? = nil,
    activateSpace: ((Int) async throws -> Void)? = nil
  ) {
    self.windows = windows
    self.displays = displays
    self.tiling = tiling
    self.reload = reload ?? ConfigReload(tiling: tiling, windows: windows)
    self.activateSpace =
      activateSpace ?? { index in
        try await Self.defaultActivateSpace(
          index: index,
          windows: windows,
          tiling: tiling
        )
      }
  }

  func dispatch(_ request: IPCRequest) async -> IPCResponse {
    switch request.command {
    case .query(let kind, let selection):
      return QueryCommandHandler(resolver: QueryResolver(windows: windows, tiling: tiling))
        .dispatch(
          id: request.id,
          kind: kind,
          selection: selection
        )

    case .spaceActivate(let index):
      return await IPCCommandError.catching(id: request.id) {
        guard index > 0 else {
          throw IPCCommandError.invalidRequest("invalid space index: \(index)")
        }
        try await activateSpace(index)
        return .acknowledged(id: request.id)
      }

    case .reload(let command):
      return IPCCommandError.catching(id: request.id) {
        switch command {
        case .begin(let processID):
          guard processID > 0 else {
            throw IPCCommandError.invalidRequest("invalid reload process ID: \(processID)")
          }
          return .success(id: request.id, message: try reload.begin(processID: processID))
        case .commit(let token):
          try reload.commit(token: token)
        case .rollback(let token):
          try reload.rollback(token: token)
        }
        return .acknowledged(id: request.id)
      }

    case .config(let command):
      return ConfigCommandHandler(
        windows: windows,
        tiling: tiling
      ).dispatch(id: request.id, command: command)

    case .displayFocus(let target):
      return DisplayCommandHandler(
        windows: windows,
        displays: displays,
        platform: tiling.platform
      ).dispatch(
        id: request.id,
        target: target
      )

    case .window(let command):
      return await WindowCommandHandler(
        windows: windows,
        tiling: tiling
      ).dispatch(id: request.id, command: command)

    case .rule(let command):
      return RuleCommandHandler(tiling: tiling, reload: reload).dispatch(
        request,
        command: command
      )
    }
  }

  private static func defaultActivateSpace(
    index: Int,
    windows: Windows,
    tiling: Tiling
  ) async throws {
    let snapshot = try await tiling.platform.spaces.activate(index: index)
    if let focusedID = snapshot.activeSpaceID,
      focusedID.rawValue != tiling.model.activeSpace.current,
      let focusedSpace = snapshot.displays.flatMap(\.spaces).first(where: { $0.id == focusedID })
    {
      SpaceLifecycleHandler(windows: windows, tiling: tiling).handle(
        .changed(Space(id: focusedID.rawValue, type: SwmCore.SpaceType(focusedSpace.type)))
      )
    } else {
      SpaceLifecycleHandler(windows: windows, tiling: tiling)
        .refresh()
    }
  }
}
