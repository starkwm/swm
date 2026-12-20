import StarkSkyLight

extension SpaceType {
  init(_ type: StarkSkyLight.SpaceType) {
    switch type {
    case .desktop: self = .normal
    case .fullscreen: self = .fullscreen
    case .unknown: self = .unknown
    }
  }
}
