import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum NativePhotoProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func crop(
        data: Data,
        aspect: NativePhotoAspect,
        preferHEIF: Bool
    ) -> Data? {
        guard var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        let extent = image.extent.integral
        guard !extent.isEmpty else { return nil }

        let targetRatio = Double(aspect.ratio)
        guard let crop = NativeCameraPolicy.aspectCrop(
            width: Double(extent.width),
            height: Double(extent.height),
            targetAspectRatio: targetRatio
        ) else { return nil }

        let cropRect = CGRect(
            x: extent.minX + crop.x,
            y: extent.minY + crop.y,
            width: crop.width,
            height: crop.height
        ).integral
        image = image.cropped(to: cropRect)
        guard let cgImage = context.createCGImage(image, from: image.extent.integral) else {
            return nil
        }

        let output = NSMutableData()
        let fileType: UTType = preferHEIF ? .heic : .jpeg
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData,
            fileType.identifier as CFString,
            1,
            nil
        ) else { return nil }

        var metadata: [CFString: Any] = [:]
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            metadata = properties
        }
        metadata[kCGImagePropertyOrientation] = 1
        metadata[kCGImageDestinationLossyCompressionQuality] = 0.96
        CGImageDestinationAddImage(destination, cgImage, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
