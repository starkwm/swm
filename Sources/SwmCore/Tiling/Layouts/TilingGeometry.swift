import CoreGraphics

package enum TilingLimits {
  package static let minimumWindowLength: CGFloat = 1

  package static let ratioRange: ClosedRange<CGFloat> = 0.1...0.9

  package static func clampedRatio(_ ratio: CGFloat) -> CGFloat {
    min(max(ratio, ratioRange.lowerBound), ratioRange.upperBound)
  }

  /// Moves a split so both sides get at least their minimum length, when both fit.
  package static func allocation(
    _ preferred: CGFloat,
    of available: CGFloat,
    firstMinimum: CGFloat,
    secondMinimum: CGFloat
  ) -> CGFloat {
    guard firstMinimum + secondMinimum <= available else { return preferred }
    return min(max(preferred, firstMinimum), available - secondMinimum)
  }
}

extension CGSize {
  package var meetsTilingMinimum: Bool {
    width >= TilingLimits.minimumWindowLength && height >= TilingLimits.minimumWindowLength
  }
}

extension SpaceSettings {
  package var tilingGap: CGFloat { CGFloat(gap) }

  package func usableTilingBounds(in bounds: CGRect) -> CGRect? {
    let usableBounds = tilingBounds(in: bounds)
    return usableBounds.size.meetsTilingMinimum ? usableBounds : nil
  }

  package func tilingBounds(in bounds: CGRect) -> CGRect {
    let (top, bottom) = (CGFloat(padding.top), CGFloat(padding.bottom))
    let (left, right) = (CGFloat(padding.left), CGFloat(padding.right))

    return CGRect(
      x: bounds.minX + left,
      y: bounds.minY + top,
      width: max(0, bounds.width - left - right),
      height: max(0, bounds.height - top - bottom)
    )
  }
}
