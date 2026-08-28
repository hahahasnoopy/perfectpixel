import XCTest
@testable import PerfectPixelFloating

final class ImageFitCalculatorTests: XCTestCase {
  func testFitsLandscapeImageWithinScreenRatio() {
    let calculator = ImageFitCalculator(controlsWidth: 280)
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)

    let result = calculator.contentSize(imageSize: NSSize(width: 1920, height: 1080), availableScreen: screen)

    XCTAssertNotNil(result)
    XCTAssertEqual(result?.height ?? 0, 648, accuracy: 0.01)
    XCTAssertEqual(result?.width ?? 0, 1432, accuracy: 0.01)
  }

  func testDoesNotUpscaleSmallImage() {
    let calculator = ImageFitCalculator(controlsWidth: 280)
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)

    let result = calculator.contentSize(imageSize: NSSize(width: 320, height: 200), availableScreen: screen)

    XCTAssertEqual(result?.width ?? 0, 600, accuracy: 0.01)
    XCTAssertEqual(result?.height ?? 0, 200, accuracy: 0.01)
  }

  func testRejectsInvalidImageSize() {
    let calculator = ImageFitCalculator(controlsWidth: 280)
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)

    XCTAssertNil(calculator.contentSize(imageSize: .zero, availableScreen: screen))
  }
}
