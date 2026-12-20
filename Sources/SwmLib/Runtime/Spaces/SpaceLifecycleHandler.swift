@MainActor
struct SpaceLifecycleHandler {
  let windows: Windows

  let tiling: Tiling

  func handle(_ event: SpaceEvent) {
    switch event {
    case .changed(let space):
      spaceChanged(with: space)
    case .unavailable:
      tiling.activeSpaceBecameUnavailable()
      refresh()
      log("space changed to an unavailable space \(tiling.model.activeSpace)", level: .warn)
    }
  }

  func refresh() {
    tiling.cancelAnimations()
    windows.refreshWindows()
    replayLostFocusedEvent()
    tiling.reconcileAndReflowVisibleSpaces()
  }

  private func spaceChanged(with space: Space) {
    tiling.activeSpaceDidChange(to: space.id)
    refresh()

    log("space changed \(space) \(tiling.model.activeSpace)")
  }

  private func replayLostFocusedEvent() {
    for windowID in windows.lostFocusedWindowIDsSnapshot() {
      guard let window = windows.window(by: windowID) else { continue }
      guard !window.isMinimized else { continue }

      windows.replayLostFocusedEvent(for: windowID)
    }
  }
}
