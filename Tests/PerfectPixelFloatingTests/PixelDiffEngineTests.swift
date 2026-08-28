import XCTest
@testable import PerfectPixelFloating

final class PixelDiffEngineTests: XCTestCase {
  func testIdenticalPixelsHaveNoDifference() {
    let pixels = [UInt8](repeating: 100, count: 8)
    let result = PixelDiffEngine(threshold: 8).compare(
      lhs: pixels, rhs: pixels, width: 2, height: 1
    )

    XCTAssertEqual(result?.changedPixels, 0)
    XCTAssertEqual(result?.differenceRatio, 0)
  }

  func testSmallChangesBelowThresholdAreIgnored() {
    let lhs = [UInt8](repeating: 100, count: 4)
    let rhs = [UInt8](repeating: 105, count: 4)
    let result = PixelDiffEngine(threshold: 8).compare(
      lhs: lhs, rhs: rhs, width: 1, height: 1
    )

    XCTAssertEqual(result?.changedPixels, 0)
  }

  func testChangedPixelIsIncludedInMask() {
    let lhs = [UInt8](repeating: 0, count: 8)
    let rhs = [UInt8](repeating: 0, count: 8).enumerated().map { index, value in
      index == 4 ? 255 : value
    }
    let result = PixelDiffEngine(threshold: 8).compare(
      lhs: lhs, rhs: rhs, width: 2, height: 1
    )

    XCTAssertEqual(result?.changedPixels, 1)
    XCTAssertEqual(result?.maximumChannelDelta, 255)
    XCTAssertEqual(result?.mask, [0, 255])
  }

  func testInvalidBufferReturnsNil() {
    let result = PixelDiffEngine().compare(
      lhs: [0, 1], rhs: [0, 1], width: 2, height: 2
    )

    XCTAssertNil(result)
  }
}
