import AppKit

struct OverlayState {
  var imageURL: URL?
  var imageSize: NSSize
  var opacity: Double
  var rotationDegrees: Double
  var revealFraction: CGFloat
  var zoom: CGFloat
  var offset: CGSize
  var isLocked: Bool
  var isClickThrough: Bool

  static let initial = OverlayState(
    imageURL: nil,
    imageSize: .zero,
    opacity: 0.55,
    rotationDegrees: 0,
    revealFraction: 0,
    zoom: 1,
    offset: .zero,
    isLocked: false,
    isClickThrough: false
  )

  var hasImage: Bool {
    imageSize != .zero
  }
}
