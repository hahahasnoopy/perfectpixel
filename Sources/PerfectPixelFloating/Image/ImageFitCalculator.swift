import AppKit

struct ImageFitCalculator {
  var controlsWidth: CGFloat
  var screenRatio: CGFloat = 0.72

  func contentSize(imageSize: NSSize, availableScreen: NSRect, minimum: NSSize = NSSize(width: 180, height: 140)) -> NSSize? {
    guard imageSize.width > 0, imageSize.height > 0 else { return nil }

    let maxImageSize = NSSize(
      width: max(availableScreen.width * screenRatio - controlsWidth, minimum.width - controlsWidth),
      height: max(availableScreen.height * screenRatio, minimum.height)
    )

    let ratio = min(
      maxImageSize.width / imageSize.width,
      maxImageSize.height / imageSize.height,
      1
    )

    let fittedImageSize = NSSize(
      width: imageSize.width * ratio,
      height: imageSize.height * ratio
    )

    return NSSize(
      width: max(fittedImageSize.width + controlsWidth, minimum.width),
      height: max(fittedImageSize.height, minimum.height)
    )
  }
}
