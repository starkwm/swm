import CHIServices
import Carbon

private func processEventHandler(
  _: EventHandlerCallRef?,
  event: EventRef?,
  context: UnsafeMutableRawPointer?
) -> OSStatus {
  guard let event = event else { return noErr }
  guard let context else { return noErr }

  let processes = Unmanaged<Processes>.fromOpaque(context).takeUnretainedValue()
  return processes.handle(event: event)
}

@MainActor
public final class Processes {
  private var processes = [UInt32: Process]()
  private let events: any EventSink

  public convenience init(events: Events) {
    self.init(events: events as any EventSink)
  }

  init(events: any EventSink) {
    self.events = events
  }

  convenience init(tracking processes: [Process], events: any EventSink) {
    self.init(events: events)
    for process in processes {
      self.processes[process.psn.lowLongOfPSN] = process
    }
  }

  public func observe() -> Result<Void, ObservationError> {
    addRunningProcesses()

    let eventTypes = [
      EventTypeSpec(
        eventClass: OSType(kEventClassApplication),
        eventKind: OSType(kEventAppLaunched)
      ),
      EventTypeSpec(
        eventClass: OSType(kEventClassApplication),
        eventKind: OSType(kEventAppTerminated)
      ),
      EventTypeSpec(
        eventClass: OSType(kEventClassApplication),
        eventKind: OSType(kEventAppFrontSwitched)
      ),
    ]

    let result = InstallEventHandler(
      GetApplicationEventTarget(),
      processEventHandler,
      eventTypes.count,
      eventTypes,
      Unmanaged.passUnretained(self).toOpaque(),
      nil
    )

    return result == noErr
      ? .success(()) : .failure(ObservationError(description: "failed to install event handler"))
  }

  func all() -> [Process] {
    Array(processes.values)
  }

  func find(by psn: ProcessSerialNumber) -> Process? {
    processes[psn.lowLongOfPSN]
  }

  nonisolated func handle(event: EventRef) -> OSStatus {
    var psn = ProcessSerialNumber()

    GetEventParameter(
      event,
      UInt32(kEventParamProcessID),
      UInt32(typeProcessSerialNumber),
      nil,
      MemoryLayout<ProcessSerialNumber>.size,
      nil,
      &psn
    )

    let eventKind = Int(GetEventKind(event))
    DispatchQueue.main.async { [self] in
      handle(eventKind: eventKind, psn: psn)
    }

    return noErr
  }

  private func handle(eventKind: Int, psn: ProcessSerialNumber) {
    switch eventKind {
    case kEventAppLaunched:
      applicationLaunched(with: psn)

    case kEventAppTerminated:
      applicationTerminated(with: psn)

    case kEventAppFrontSwitched:
      applicationFrontSwitched(to: psn)

    default:
      break
    }
  }

  private func addRunningProcesses() {
    var psn = ProcessSerialNumber()

    while SWMGetNextProcess(&psn) == noErr {
      guard let process = Process(psn: psn) else { continue }
      processes[process.psn.lowLongOfPSN] = process
    }
  }

  private func applicationLaunched(with psn: ProcessSerialNumber) {
    guard processes[psn.lowLongOfPSN] == nil else { return }
    guard let process = Process(psn: psn) else { return }

    processes[process.psn.lowLongOfPSN] = process

    events.post(.application(.launched(process)))
  }

  private func applicationTerminated(with psn: ProcessSerialNumber) {
    guard let process = processes[psn.lowLongOfPSN] else { return }

    processes.removeValue(forKey: psn.lowLongOfPSN)
    process.terminated = true

    events.post(.application(.terminated(process)))
  }

  private func applicationFrontSwitched(to psn: ProcessSerialNumber) {
    guard let process = processes[psn.lowLongOfPSN] else { return }

    events.post(.application(.frontSwitched(process)))
  }
}
