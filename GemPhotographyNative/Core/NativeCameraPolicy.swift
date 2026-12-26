import Foundation

public enum NativeCameraPolicy {
    public static func bounded(_ value: Double, minimum: Double, maximum: Double) -> Double {
        let lower = min(minimum, maximum)
        let upper = max(minimum, maximum)
        guard value.isFinite else { return lower }
        return min(max(value, lower), upper)
    }

    public static func zoomStops(minimum: Double, maximum: Double) -> [Double] {
        guard minimum.isFinite, maximum.isFinite, minimum > 0, maximum >= minimum else {
            return [1]
        }
        let standard = [0.5, 1.0, 2.0, 4.0, 8.0]
        let available = standard.filter { $0 >= minimum - 0.03 && $0 <= maximum + 0.03 }
        if available.isEmpty { return [bounded(1, minimum: minimum, maximum: maximum)] }
        return available
    }

    public static func megapixels(width: Int, height: Int) -> Int {
        guard width > 0, height > 0 else { return 0 }
        // Marketing megapixels are the integer sensor-resolution class (48 MP),
        // not a rounded-up count of the exact Bayer/processed pixel grid.
        return Int(Double(width) * Double(height) / 1_000_000)
    }

    public static func videoFrameRateOptions(minimum: Double, maximum: Double) -> [Int] {
        guard minimum.isFinite, maximum.isFinite, minimum > 0, maximum >= minimum else {
            return []
        }
        return [24, 25, 30, 48, 50, 60, 100, 120, 240]
            .filter { Double($0) >= minimum - 0.25 && Double($0) <= maximum + 0.25 }
    }

    public static func aspectCrop(
        width: Double,
        height: Double,
        targetAspectRatio: Double
    ) -> (x: Double, y: Double, width: Double, height: Double)? {
        guard width.isFinite, height.isFinite, targetAspectRatio.isFinite,
              width > 0, height > 0, targetAspectRatio > 0 else { return nil }
        let sourceRatio = width / height
        if sourceRatio > targetAspectRatio {
            let cropWidth = height * targetAspectRatio
            return ((width - cropWidth) / 2, 0, cropWidth, height)
        }
        let cropHeight = width / targetAspectRatio
        return (0, (height - cropHeight) / 2, width, cropHeight)
    }

    public static func normalizedHistogram(_ bins: [Double]) -> [Double] {
        let total = bins.reduce(0) { $0 + max(0, $1) }
        guard total > 0 else { return Array(repeating: 0, count: bins.count) }
        return bins.map { max(0, $0) / total }
    }
}
