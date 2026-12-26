import Foundation

public struct PhotoSizeOption: Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var megapixels: Int {
        Int((Double(width) * Double(height) / 1_000_000).rounded())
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
