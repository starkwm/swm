import CoreGraphics

package enum WindowDisposition: Equatable {
  case tiled

  case floating(WindowExclusionReason)

  case excluded(WindowExclusionReason)

  case pending

  package var state: String {
    switch self {
    case .tiled: "tiled"
    case .floating: "floating"
    case .excluded: "excluded"
    case .pending: "pending"
    }
  }

  package var reason: WindowExclusionReason? {
    switch self {
    case .floating(let reason), .excluded(let reason): reason
    case .tiled, .pending: nil
    }
  }
}

package enum WindowExclusionReason: String, Equatable {
  case manual

  case rule

  case floatLayout = "float-layout"

  case multipleSpaces = "multiple-spaces"

  case nativeFullscreen = "native-fullscreen"

  case unsupportedSubrole = "unsupported-subrole"

  case notMovable = "not-movable"

  case notResizable = "not-resizable"

  case dialog

  case minimized
}

package struct TilingWindowSnapshot: Equatable {
  package let id: CGWindowID

  package let displayID: String?

  package let subrole: String?

  package let isMinimized: Bool

  package let isMovable: Bool

  package let isResizable: Bool

  package var isDialog = false

  package var hasUnavailableFacts = false

  package var app: String? = nil
  package var title: String? = nil
  package var bundleID: String? = nil

  package init(
    id: CGWindowID, displayID: String?, subrole: String?, isMinimized: Bool, isMovable: Bool,
    isResizable: Bool, isDialog: Bool = false, hasUnavailableFacts: Bool = false,
    app: String? = nil, title: String? = nil, bundleID: String? = nil
  ) {
    self.id = id
    self.displayID = displayID
    self.subrole = subrole
    self.isMinimized = isMinimized
    self.isMovable = isMovable
    self.isResizable = isResizable
    self.isDialog = isDialog
    self.hasUnavailableFacts = hasUnavailableFacts
    self.app = app
    self.title = title
    self.bundleID = bundleID
  }
}

package enum WindowEligibilityPolicy {
  /// Whether a standard window behaves like a dialog rather than a document window.
  ///
  /// Modal windows are dialogs. So are windows that can be closed but not made full
  /// screen, such as settings windows, open and save panels, and splash screens.
  /// Windows with neither button, such as borderless terminals, are not.
  package static func isDialog(
    isModal: Bool,
    hasCloseButton: Bool,
    isFullscreenButtonEnabled: Bool
  ) -> Bool {
    isModal || (hasCloseButton && !isFullscreenButtonEnabled)
  }

  package static func disposition(
    for window: TilingWindowSnapshot,
    topology: SpaceTopology,
    allowsDialogTiling: Bool = false
  ) -> WindowDisposition {
    guard !window.hasUnavailableFacts else { return .pending }
    guard window.subrole == "AXStandardWindow" else {
      return .excluded(.unsupportedSubrole)
    }
    guard window.isMovable else { return .excluded(.notMovable) }
    guard window.isResizable else { return .floating(.notResizable) }
    guard window.displayID != nil else { return .pending }

    let membership = topology.spaceIDsByWindowID[window.id] ?? []
    let normalSpaceIDs = topology.normalSpaceIDs(for: window.id)

    if normalSpaceIDs.count > 1 {
      return .floating(.multipleSpaces)
    }
    if normalSpaceIDs.count == 1 {
      return window.isDialog && !allowsDialogTiling ? .floating(.dialog) : .tiled
    }
    if membership.contains(where: { topology.spacesByID[$0]?.type == .fullscreen }) {
      return .excluded(.nativeFullscreen)
    }

    return .pending
  }
}
