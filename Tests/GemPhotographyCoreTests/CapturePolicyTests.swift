import XCTest
@testable import GemPhotographyCore

final class CapturePolicyTests: XCTestCase {
    func testProcessedFormatsAreExposedOnlyWhenAvailable() {
        XCTAssertEqual(
            CapturePolicy.availableModeNames(
                supportsHEIF: false,
                supportsJPEG: true,
                supportsBayerRAW: false,
                supportsProRAW: false
            ),
            ["JPEG"]
        )
    }

    func testRAWPlusHEIFRequiresBothCapabilities() {
        let noProcessed = CapturePolicy.availableModeNames(
            supportsHEIF: false,
            supportsJPEG: true,
            supportsBayerRAW: true,
            supportsProRAW: false
        )
        XCTAssertFalse(noProcessed.contains("RAW + HEIF"))

        let bothAvailable = CapturePolicy.availableModeNames(
            supportsHEIF: true,
            supportsJPEG: true,
            supportsBayerRAW: true,
            supportsProRAW: false
        )
        XCTAssertTrue(bothAvailable.contains("RAW + HEIF"))
    }

    func testProRAWIsNeverInventedWithoutAProRAWPixelFormat() {
        let formats = CapturePolicy.availableModeNames(
            supportsHEIF: true,
            supportsJPEG: true,
            supportsBayerRAW: true,
            supportsProRAW: false
        )
        XCTAssertFalse(formats.contains("Apple ProRAW"))
        XCTAssertTrue(formats.contains("Bayer RAW"))
    }

    func testProRAWAndBayerRAWAreDistinctCapabilities() {
        let formats = CapturePolicy.availableModeNames(
            supportsHEIF: true,
            supportsJPEG: true,
            supportsBayerRAW: false,
            supportsProRAW: true
        )
        XCTAssertTrue(formats.contains("Apple ProRAW"))
        XCTAssertFalse(formats.contains("Bayer RAW"))
        XCTAssertTrue(formats.contains("RAW + HEIF"))
    }

    func testClampHandlesBothBoundsAndNonFiniteValues() {
        XCTAssertEqual(CapturePolicy.clamp(-5, lower: 0, upper: 1), 0)
        XCTAssertEqual(CapturePolicy.clamp(5, lower: 0, upper: 1), 1)
        XCTAssertEqual(CapturePolicy.clamp(0.4, lower: 0, upper: 1), 0.4)
        XCTAssertEqual(CapturePolicy.clamp(.infinity, lower: 0, upper: 1), 0)
    }

    func testResolutionOptionsAreUniqueAndSortedByPixelArea() {
        let options = [
            PhotoSizeOption(width: 4032, height: 3024),
            PhotoSizeOption(width: 1920, height: 1080),
            PhotoSizeOption(width: 4032, height: 3024),
            PhotoSizeOption(width: 8064, height: 6048)
        ]
        let sorted = CapturePolicy.sortedResolutions(options)
        XCTAssertEqual(sorted.count, 3)
        XCTAssertEqual(sorted.first?.megapixels, 2)
        XCTAssertEqual(sorted.last?.megapixels, 48)
    }

    func testProcessingStrengthAndTexturePreservationPolicies() {
        XCTAssertEqual(CapturePolicy.normalizedEffectStrength(-1), 0)
        XCTAssertEqual(CapturePolicy.normalizedEffectStrength(0.35), 0.35)
        XCTAssertEqual(CapturePolicy.normalizedEffectStrength(2), 1)
        XCTAssertEqual(CapturePolicy.normalizedEffectStrength(.nan), 0)

        let unprotected = CapturePolicy.effectiveSkinSmoothing(
            smoothing: 0.8,
            texturePreservation: 0
        )
        let protected = CapturePolicy.effectiveSkinSmoothing(
            smoothing: 0.8,
            texturePreservation: 1
        )
        XCTAssertGreaterThan(unprotected, protected)
        XCTAssertEqual(protected, 0.8 * 0.28, accuracy: 0.000001)
    }

    func testFaceMaskInvalidatesOnlyWhenFaceEffectsBecomeNeededOrUnused() {
        XCTAssertTrue(CapturePolicy.shouldInvalidateFaceMask(
            previouslyNeeded: false,
            currentlyNeeded: true
        ))
        XCTAssertTrue(CapturePolicy.shouldInvalidateFaceMask(
            previouslyNeeded: true,
            currentlyNeeded: false
        ))
        XCTAssertFalse(CapturePolicy.shouldInvalidateFaceMask(
            previouslyNeeded: true,
            currentlyNeeded: true
        ))
        XCTAssertFalse(CapturePolicy.shouldInvalidateFaceMask(
            previouslyNeeded: false,
            currentlyNeeded: false
        ))
    }

    func testYCbCrConversionHandlesVideoAndFullRangeGray() {
        let videoBlack = CapturePolicy.yCbCrToRGB(
            y: 16, cb: 128, cr: 128, matrix: "ITU_R_709_2", isVideoRange: true
        )
        XCTAssertEqual(videoBlack.red, 0, accuracy: 0.000001)
        XCTAssertEqual(videoBlack.green, 0, accuracy: 0.000001)
        XCTAssertEqual(videoBlack.blue, 0, accuracy: 0.000001)

        let videoWhite = CapturePolicy.yCbCrToRGB(
            y: 235, cb: 128, cr: 128, matrix: "ITU_R_709_2", isVideoRange: true
        )
        XCTAssertEqual(videoWhite.red, 1, accuracy: 0.000001)
        XCTAssertEqual(videoWhite.green, 1, accuracy: 0.000001)
        XCTAssertEqual(videoWhite.blue, 1, accuracy: 0.000001)

        let fullGray = CapturePolicy.yCbCrToRGB(
            y: 127.5, cb: 128, cr: 128, matrix: "709", isVideoRange: false
        )
        XCTAssertEqual(fullGray.red, 0.5, accuracy: 0.000001)
        XCTAssertEqual(fullGray.green, 0.5, accuracy: 0.000001)
        XCTAssertEqual(fullGray.blue, 0.5, accuracy: 0.000001)
    }

    func testYCbCrConversionUsesTheSelectedMatrix() {
        let y = 16 + 0.2126 * 219
        let cb = 128 - (0.2126 / (2 * (1 - 0.0722))) * 224
        let cr = 240.0
        let red709 = CapturePolicy.yCbCrToRGB(
            y: y, cb: cb, cr: cr, matrix: "ITU_R_709_2", isVideoRange: true
        )
        XCTAssertEqual(red709.red, 1, accuracy: 0.005)
        XCTAssertEqual(red709.green, 0, accuracy: 0.005)
        XCTAssertEqual(red709.blue, 0, accuracy: 0.005)

        let red601 = CapturePolicy.yCbCrToRGB(
            y: 16 + 0.299 * 219,
            cb: 128 - (0.299 / (2 * (1 - 0.114))) * 224,
            cr: 240,
            matrix: "ITU_R_601_4",
            isVideoRange: true
        )
        XCTAssertEqual(red601.red, 1, accuracy: 0.005)
        XCTAssertEqual(red601.green, 0, accuracy: 0.005)
        XCTAssertEqual(red601.blue, 0, accuracy: 0.005)
    }

    func testPreviewAssistSettingsAreClamped() {
        XCTAssertEqual(CapturePolicy.previewZebraThreshold(0.2), 0.65)
        XCTAssertEqual(CapturePolicy.previewZebraThreshold(0.92), 0.92)
        XCTAssertEqual(CapturePolicy.previewZebraThreshold(1.2), 0.995)
        XCTAssertEqual(CapturePolicy.previewZebraThreshold(.nan), 0.65)
        XCTAssertEqual(CapturePolicy.previewAssistStrength(-0.5), 0)
        XCTAssertEqual(CapturePolicy.previewAssistStrength(0.45), 0.45)
        XCTAssertEqual(CapturePolicy.previewAssistStrength(2), 1)
    }

    func testPreviewScaleAndFaceAnalysisCadence() {
        XCTAssertEqual(CapturePolicy.previewScale(width: 1280, height: 720), 1)
        XCTAssertEqual(CapturePolicy.previewScale(width: 4032, height: 3024), 1920.0 / 4032.0)
        XCTAssertEqual(CapturePolicy.previewScale(width: 0, height: 1080), 1)

        XCTAssertTrue(CapturePolicy.shouldRefreshFaceMask(frameNumber: 1, interval: 8))
        XCTAssertFalse(CapturePolicy.shouldRefreshFaceMask(frameNumber: 2, interval: 8))
        XCTAssertTrue(CapturePolicy.shouldRefreshFaceMask(frameNumber: 8, interval: 8))
        XCTAssertFalse(CapturePolicy.shouldRefreshFaceMask(frameNumber: 0, interval: 8))
    }

    func testRAWModeClassification() {
        XCTAssertTrue(CapturePolicy.isRawMode("Bayer RAW"))
        XCTAssertTrue(CapturePolicy.isRawMode("Apple ProRAW"))
        XCTAssertTrue(CapturePolicy.isRawMode("RAW + HEIF"))
        XCTAssertFalse(CapturePolicy.isRawMode("HEIF"))
        XCTAssertFalse(CapturePolicy.isRawMode("JPEG"))
    }
}
