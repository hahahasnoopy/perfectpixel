import Foundation

struct PixelDiffResult {
  let width: Int
  let height: Int
  let changedPixels: Int
  let totalPixels: Int
  let differenceRatio: Double
  let maximumChannelDelta: UInt8
  let mask: [UInt8]

  var percentage: Double { differenceRatio * 100 }
}

struct PixelDiffEngine {
  var threshold: UInt8 = 8

  func compare(lhs: [UInt8], rhs: [UInt8], width: Int, height: Int, bytesPerPixel: Int = 4) -> PixelDiffResult? {
    guard width > 0, height > 0, bytesPerPixel > 0 else { return nil }

    let pixelCount = width * height
    let requiredBytes = pixelCount * bytesPerPixel
    guard lhs.count >= requiredBytes, rhs.count >= requiredBytes else { return nil }

    var changedPixels = 0
    var maximumChannelDelta: UInt8 = 0
    var mask = [UInt8](repeating: 0, count: pixelCount)

    for pixelIndex in 0..<pixelCount {
      let start = pixelIndex * bytesPerPixel
      var pixelDelta: UInt8 = 0

      for channel in 0..<bytesPerPixel {
        let left = lhs[start + channel]
        let right = rhs[start + channel]
        let delta = left >= right ? left - right : right - left
        pixelDelta = max(pixelDelta, delta)
        maximumChannelDelta = max(maximumChannelDelta, delta)
      }

      if pixelDelta > threshold {
        changedPixels += 1
        mask[pixelIndex] = 255
      }
    }

    return PixelDiffResult(
      width: width,
      height: height,
      changedPixels: changedPixels,
      totalPixels: pixelCount,
      differenceRatio: Double(changedPixels) / Double(pixelCount),
      maximumChannelDelta: maximumChannelDelta,
      mask: mask
    )
  }
}
