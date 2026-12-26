import Foundation

private var passed = 0
private var failed = 0

private func check(_ name: String, _ condition: @autoclosure () -> Bool) {
    if condition() {
        passed += 1
        print("PASS: \(name)")
    } else {
        failed += 1
        fputs("FAIL: \(name)\n", stderr)
    }
}

@main
struct CapturePolicySmokeTests {
    static func main() {
        let jpegOnly = CapturePolicy.availableModeNames(
            supportsHEIF: false, supportsJPEG: true,
            supportsBayerRAW: false, supportsProRAW: false
        )
        check("JPEG-only capability exposes JPEG", jpegOnly == ["JPEG"])

        let noHEIFBracket = CapturePolicy.availableModeNames(
            supportsHEIF: false, supportsJPEG: true,
            supportsBayerRAW: true, supportsProRAW: false
        )
        check("RAW+HEIF hidden without HEIF support", !noHEIFBracket.contains("RAW + HEIF"))

        let bayerOnly = CapturePolicy.availableModeNames(
            supportsHEIF: true, supportsJPEG: true,
            supportsBayerRAW: true, supportsProRAW: false
        )
        check("Bayer RAW reported when available", bayerOnly.contains("Bayer RAW"))
        check("ProRAW not invented from Bayer RAW", !bayerOnly.contains("Apple ProRAW"))
        check("RAW+HEIF available when both are supported", bayerOnly.contains("RAW + HEIF"))

        let proRAWOnly = CapturePolicy.availableModeNames(
            supportsHEIF: true, supportsJPEG: true,
            supportsBayerRAW: false, supportsProRAW: true
        )
        check("ProRAW reported independently", proRAWOnly.contains("Apple ProRAW"))
        check("Bayer RAW not invented from ProRAW", !proRAWOnly.contains("Bayer RAW"))

        check("Lower clamp works", CapturePolicy.clamp(-5, lower: 0, upper: 1) == 0)
        check("Upper clamp works", CapturePolicy.clamp(5, lower: 0, upper: 1) == 1)
        check("Non-finite values are made safe", CapturePolicy.clamp(.infinity, lower: 0, upper: 1) == 0)
        check("Effect strength clamps to 0...1", CapturePolicy.normalizedEffectStrength(1.7) == 1)
        let graySample = CapturePolicy.yCbCrToRGB(
            y: 125.5, cb: 128, cr: 128, matrix: "ITU_R_709_2", isVideoRange: true
        )
        check("YCbCr video-range neutral sample converts to gray", abs(graySample.red - 0.5) < 0.000001 && abs(graySample.green - 0.5) < 0.000001 && abs(graySample.blue - 0.5) < 0.000001)
        check("Zebra threshold has a safe lower bound", CapturePolicy.previewZebraThreshold(0.1) == 0.65)
        check("Zebra threshold has a safe upper bound", CapturePolicy.previewZebraThreshold(1.2) == 0.995)
        check("Focus-peaking strength clamps to 0...1", CapturePolicy.previewAssistStrength(1.5) == 1)
        check("Negative effect strength clamps to zero", CapturePolicy.normalizedEffectStrength(-0.4) == 0)
        check("Texture preservation reduces smoothing strength", CapturePolicy.effectiveSkinSmoothing(smoothing: 1, texturePreservation: 1) < CapturePolicy.effectiveSkinSmoothing(smoothing: 1, texturePreservation: 0))
        check("Preview scaling preserves small frames", CapturePolicy.previewScale(width: 1280, height: 720) == 1)
        check("Preview scaling caps large frames at 1920", abs(CapturePolicy.previewScale(width: 4032, height: 3024) - (1920.0 / 4032.0)) < 0.000001)
        check("Face detection starts on the first frame", CapturePolicy.shouldRefreshFaceMask(frameNumber: 1))
        check("Face detection refreshes at the configured interval", CapturePolicy.shouldRefreshFaceMask(frameNumber: 16, interval: 8))
        check("Face detection skips intermediate frames", !CapturePolicy.shouldRefreshFaceMask(frameNumber: 15, interval: 8))
        check("Face mask refreshes when effects become active", CapturePolicy.shouldInvalidateFaceMask(previouslyNeeded: false, currentlyNeeded: true))
        check("Face mask clears when all face effects turn off", CapturePolicy.shouldInvalidateFaceMask(previouslyNeeded: true, currentlyNeeded: false))
        check("Face mask does not refresh on every slider tick", !CapturePolicy.shouldInvalidateFaceMask(previouslyNeeded: true, currentlyNeeded: true))

        let sizes = CapturePolicy.sortedResolutions([
            PhotoSizeOption(width: 4032, height: 3024),
            PhotoSizeOption(width: 1920, height: 1080),
            PhotoSizeOption(width: 4032, height: 3024),
            PhotoSizeOption(width: 8064, height: 6048)
        ])
        check("Resolution choices are deduplicated", sizes.count == 3)
        check("Resolution choices are sorted from low to high", sizes.first?.megapixels == 2 && sizes.last?.megapixels == 48)
        check("48 MP sensor exposes 12/24/48 MP choices", CapturePolicy.resolutionMegapixelOptions(maxMegapixels: 48) == [12, 24, 48])
        check("24 MP sensor exposes 12/24 MP choices", CapturePolicy.resolutionMegapixelOptions(maxMegapixels: 24) == [12, 24])
        check("12 MP sensor does not show unsupported 24/48 MP choices", CapturePolicy.resolutionMegapixelOptions(maxMegapixels: 12) == [12])

        print("Gem Photography capture policy tests: \(passed) passed, \(failed) failed")
        if failed > 0 {
            fatalError("Capture policy tests failed")
        }
    }
}
