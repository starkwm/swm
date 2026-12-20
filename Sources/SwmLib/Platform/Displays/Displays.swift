import CoreGraphics
import SwmCore

private func displayReconfigurationCallback(
  displayID: CGDirectDisplayID,
  flags: CGDisplayChangeSummaryFlags,
  userInfo: UnsafeMutableRawPointer?
) {
  guard let userInfo else { return }

  let displays = Unmanaged<Displays>.fromOpaque(userInfo).takeUnretainedValue()
  Task { @MainActor in
    displays.displayReconfiguration(displayID: displayID, flags: flags)
  }
}

@MainActor
public final class Displays {
  var lastActiveDisplayID: String? {
    activeDisplay.last
  }

  private(set) var activeDisplay: TrackedState<String>

  private let events: any EventSink

  public convenience init(events: Events) {
    self.init(events: events as any EventSink)
  }

  init(events: any EventSink) {
    self.events = events
    activeDisplay = TrackedState(current: Spaces.active().flatMap(Spaces.display(for:)))
  }

  public func observe() -> Result<Void, ObservationError> {
    let result = CGDisplayRegisterReconfigurationCallback(
      displayReconfigurationCallback,
      Unmanaged.passUnretained(self).toOpaque()
    )

    return result == .success
      ? .success(())
      : .failure(ObservationError(description: "failed to register display callback: \(result)"))
  }

  func activeDisplayDidChange() {
    guard let activeDisplayID = Spaces.active().flatMap(Spaces.display(for:)) else { return }
    activeDisplay.update(to: activeDisplayID)
  }

  func displayReconfiguration(
    displayID: CGDirectDisplayID,
    flags: CGDisplayChangeSummaryFlags
  ) {
    if flags.contains(.addFlag) {
      events.post(.display(.added(displayID)))
    }

    if flags.contains(.removeFlag) {
      events.post(.display(.removed(displayID)))
    }

    if flags.contains(.movedFlag) {
      events.post(.display(.moved(displayID)))
    }

    if flags.contains(.desktopShapeChangedFlag) {
      events.post(.display(.resized(displayID)))
    }
  }
}
