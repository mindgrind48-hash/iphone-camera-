import Foundation

public struct PhotoSizeOption: Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var megapixels: Int {
        Int(Double(width) * Double(height) / 1_000_000)
    }
}

public enum CapturePolicy {
    /// Returns only formats backed by real capture-output capabilities.
    /// RAW+HEIF is exposed only when both a RAW pixel format and HEIF output are available.
    public static func availableModeNames(
        supportsHEIF: Bool,
        supportsJPEG: Bool,
        supportsBayerRAW: Bool,
        supportsProRAW: Bool
    ) -> [String] {
        var result: [String] = []
        if supportsHEIF { result.append("HEIF") }
        if supportsJPEG { result.append("JPEG") }
        if supportsBayerRAW { result.append("Bayer RAW") }
        if supportsProRAW { result.append("Apple ProRAW") }
        if supportsHEIF && (supportsBayerRAW || supportsProRAW) {
            result.append("RAW + HEIF")
        }
        return result
    }

    public static func clamp(_ value: Double, lower: Double, upper: Double) -> Double {
        let lowerBound = min(lower, upper)
        let upperBound = max(lower, upper)
        guard value.isFinite else { return lowerBound }
        return min(max(value, lowerBound), upperBound)
    }

    /// Safe 0...1 strength for all UI-driven image effects.
    public static func normalizedEffectStrength(_ value: Double) -> Double {
        clamp(value, lower: 0, upper: 1)
    }

    /// Safe normalized threshold for a processed-preview zebra warning.
    public static func previewZebraThreshold(_ value: Double) -> Double {
        clamp(value, lower: 0.65, upper: 0.995)
    }

    /// Safe 0...1 strength for preview edge highlighting.
    public static func previewAssistStrength(_ value: Double) -> Double {
        normalizedEffectStrength(value)
    }

    /// Converts one sampled YCbCr pixel into display-domain RGB using its declared
    /// matrix and range. Matrix names accept the common 601, 709 and 2020 labels.
    /// Unknown matrix labels use the HD 709 default.
    public static func yCbCrToRGB(
        y: Double,
        cb: Double,
        cr: Double,
        matrix: String,
        isVideoRange: Bool
    ) -> (red: Double, green: Double, blue: Double) {
        let normalizedY = clamp(
            isVideoRange ? (y - 16.0) / 219.0 : y / 255.0,
            lower: 0,
            upper: 1
        )
        let chromaScale = isVideoRange ? 224.0 : 255.0
        let blueDifference = (cb - 128.0) / chromaScale
        let redDifference = (cr - 128.0) / chromaScale

        let label = matrix.lowercased()
        let kr: Double
        let kb: Double
        if label.contains("2020") {
            kr = 0.2627
            kb = 0.0593
        } else if label.contains("601") {
            kr = 0.299
            kb = 0.114
        } else {
            kr = 0.2126
            kb = 0.0722
        }

        let red = normalizedY + 2 * (1 - kr) * redDifference
        let blue = normalizedY + 2 * (1 - kb) * blueDifference
        let kg = 1 - kr - kb
        let green = (normalizedY - kr * red - kb * blue) / kg

        return (
            red: clamp(red, lower: 0, upper: 1),
            green: clamp(green, lower: 0, upper: 1),
            blue: clamp(blue, lower: 0, upper: 1)
        )
    }

    /// High texture-preservation values reduce the amount of smoothing applied.
    public static func effectiveSkinSmoothing(
        smoothing: Double,
        texturePreservation: Double
    ) -> Double {
        normalizedEffectStrength(smoothing) *
            (1 - normalizedEffectStrength(texturePreservation) * 0.72)
    }

    /// Scale a frame down only when it is larger than the preview processing budget.
    public static func previewScale(
        width: Double,
        height: Double,
        maxDimension: Double = 1920
    ) -> Double {
        guard width.isFinite, height.isFinite, maxDimension.isFinite,
              width > 0, height > 0, maxDimension > 0 else { return 1 }
        return min(1, maxDimension / max(width, height))
    }

    /// Refresh detection on the first frame and periodically thereafter.
    public static func shouldRefreshFaceMask(frameNumber: Int, interval: Int = 8) -> Bool {
        guard frameNumber > 0 else { return false }
        let safeInterval = max(1, interval)
        return frameNumber == 1 || frameNumber % safeInterval == 0
    }

    /// Invalidate a cached face mask only when the pipeline starts or stops needing one.
    /// This avoids rerunning Vision for every small slider movement.
    public static func shouldInvalidateFaceMask(
        previouslyNeeded: Bool,
        currentlyNeeded: Bool
    ) -> Bool {
        previouslyNeeded != currentlyNeeded
    }

    /// Provides common export-size choices that do not exceed the active camera's
    /// maximum pixel count. Smaller sizes are generated by downsampling the capture.
    public static func resolutionMegapixelOptions(maxMegapixels: Int) -> [Int] {
        guard maxMegapixels > 0 else { return [] }
        let standards = [12, 24, 48].filter { $0 < maxMegapixels }
        return Array(Set(standards + [maxMegapixels])).sorted()
    }

    public static func sortedResolutions(_ values: [PhotoSizeOption]) -> [PhotoSizeOption] {
        let unique = Set(values)
        return unique.sorted {
            let lhs = Int64($0.width) * Int64($0.height)
            let rhs = Int64($1.width) * Int64($1.height)
            if lhs == rhs { return $0.width < $1.width }
            return lhs < rhs
        }
    }

    public static func isRawMode(_ name: String) -> Bool {
        name == "Bayer RAW" || name == "Apple ProRAW" || name == "RAW + HEIF"
    }
}
