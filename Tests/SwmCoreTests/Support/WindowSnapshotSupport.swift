import CoreGraphics

@testable import SwmCore

func window(
  id: CGWindowID,
  displayID: String? = "display",
  isMinimized: Bool = false,
  isResizable: Bool = true
) -> TilingWindowSnapshot {
  TilingWindowSnapshot(
    id: id,
    displayID: displayID,
    subrole: "AXStandardWindow",
    isMinimized: isMinimized,
    isMovable: true,
    isResizable: isResizable
  )
}
