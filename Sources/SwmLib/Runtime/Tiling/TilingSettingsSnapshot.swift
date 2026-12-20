import SwmCore

struct TilingSettingsSnapshot: Equatable {
  let animationDuration: Double
  let animationEasing: AnimationEasing
  let defaults: TilingLayoutSettings
  let byLayoutID: [TilingLayoutID: TilingLayoutSettings]
}
