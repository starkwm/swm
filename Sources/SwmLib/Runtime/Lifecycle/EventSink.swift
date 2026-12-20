/// Receives the runtime events that the platform observers report.
@MainActor
protocol EventSink: AnyObject {
  func post(_ event: RuntimeEvent)
}
