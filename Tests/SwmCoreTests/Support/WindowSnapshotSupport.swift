import CoreGraphics

@testable import SwmCore

func window(id: CGWindowID) -> TilingWindowSnapshot {
  TilingWindowSnapshot(
    id: id,
    displayID: "display",
    subrole: "AXStandardWindow",
    isMinimized: false,
    isMovable: true,
    isResizable: true
  )
}
