import XCTest
@testable import GemPhotographyNativeCore

final class NativeCameraPolicyTests: XCTestCase {
    func testZoomStopsOnlyIncludeSupportedValues() {
        XCTAssertEqual(
            NativeCameraPolicy.zoomStops(minimum: 0.5, maximum: 8),
            [0.5, 1, 2, 4, 8]
        )
        XCTAssertEqual(
            NativeCameraPolicy.zoomStops(minimum: 1, maximum: 4),
            [1, 2, 4]
        )
        XCTAssertEqual(
            NativeCameraPolicy.zoomStops(minimum: 1.15, maximum: 1.8),
            [1.15]
        )
    }

    func testBoundedValueHandlesInvalidInput() {
        XCTAssertEqual(NativeCameraPolicy.bounded(-3, minimum: 0, maximum: 1), 0)
        XCTAssertEqual(NativeCameraPolicy.bounded(3, minimum: 0, maximum: 1), 1)
        XCTAssertEqual(NativeCameraPolicy.bounded(0.3, minimum: 0, maximum: 1), 0.3)
        XCTAssertEqual(NativeCameraPolicy.bounded(.nan, minimum: 0, maximum: 1), 0)
    }

    func testMegapixelCalculation() {
        XCTAssertEqual(NativeCameraPolicy.megapixels(width: 4032, height: 3024), 12)
        XCTAssertEqual(NativeCameraPolicy.megapixels(width: 8064, height: 6048), 48)
        XCTAssertEqual(NativeCameraPolicy.megapixels(width: 0, height: 100), 0)
    }

    func testVideoFrameRatesAreRestrictedToSupportedRanges() {
        XCTAssertEqual(
            NativeCameraPolicy.videoFrameRateOptions(minimum: 24, maximum: 60),
            [24, 25, 30, 48, 50, 60]
        )
        XCTAssertEqual(
            NativeCameraPolicy.videoFrameRateOptions(minimum: 30, maximum: 120),
            [30, 48, 50, 60, 100, 120]
        )
        XCTAssertEqual(
            NativeCameraPolicy.videoFrameRateOptions(minimum: 121, maximum: 240),
            [240]
        )
        XCTAssertEqual(NativeCameraPolicy.videoFrameRateOptions(minimum: 0, maximum: 0), [])
    }

    func testAspectCropKeepsRequestedAspectRatio() {
        let crop = NativeCameraPolicy.aspectCrop(width: 4032, height: 3024, targetAspectRatio: 1)
        XCTAssertNotNil(crop)
        XCTAssertEqual(crop!.width, crop!.height, accuracy: 0.0001)
        XCTAssertEqual(crop!.x, 504, accuracy: 0.0001)
        XCTAssertEqual(crop!.y, 0, accuracy: 0.0001)
    }

    func testHistogramNormalizesToOne() {
        let values = NativeCameraPolicy.normalizedHistogram([1, 1, 2])
        XCTAssertEqual(values.reduce(0, +), 1, accuracy: 0.000001)
        XCTAssertEqual(values, [0.25, 0.25, 0.5])
        XCTAssertEqual(NativeCameraPolicy.normalizedHistogram([0, 0]), [0, 0])
    }
}
