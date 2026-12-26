import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum NativePhotoProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func crop(
        data: Data,
        aspect: NativePhotoAspect,
        preferHEIF: Bool
    ) -> Data? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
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
        let cropped = image.cropped(to: cropRect)
        return encode(cropped, sourceData: data, preferHEIF: preferHEIF)
    }

    /// Applies original, locally-computed retouching and looks to a processed
    /// still. RAW originals are never passed to this function or overwritten.
    static func applyingEffects(
        data: Data,
        effects: NativePhotoEffects,
        preferHEIF: Bool
    ) -> Data? {
        guard effects.isActive,
              var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        let extent = image.extent.integral
        guard !extent.isEmpty else { return nil }

        let smoothing = effects.look == .softSkin
            ? max(0.34, bounded(effects.skinSmoothing))
            : bounded(effects.skinSmoothing)
        let blemish = bounded(effects.blemishSoftening)
        if smoothing > 0.001 || blemish > 0.001 {
            image = smoothFaceSkin(
                in: image,
                smoothing: smoothing,
                texturePreservation: bounded(effects.texturePreservation),
                blemishSoftening: blemish
            )
        }

        switch effects.look {
        case .standard, .softSkin, .glow, .film:
            break
        case .vivid:
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.16,
                kCIInputContrastKey: 1.07
            ])
        case .warm:
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 7100, y: 10)
            ])
        case .cool:
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 5700, y: -8)
            ])
        case .mono:
            image = image.applyingFilter("CIPhotoEffectTonal")
        case .noir:
            image = image.applyingFilter("CIPhotoEffectNoir")
        }

        let glow = effects.look == .glow
            ? max(0.42, bounded(effects.glowIntensity))
            : bounded(effects.glowIntensity)
        if glow > 0.001 {
            let bloom = image.applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: max(8, min(36, extent.width * 0.009)),
                kCIInputIntensityKey: glow * 0.72
            ]).cropped(to: extent)
            image = bloom.applyingFilter("CIScreenBlendMode", parameters: [
                kCIInputBackgroundImageKey: image
            ]).cropped(to: extent)
        }

        let grain = effects.look == .film
            ? max(0.18, bounded(effects.grainIntensity))
            : bounded(effects.grainIntensity)
        if grain > 0.001 {
            image = addFilmGrain(to: image, amount: grain, extent: extent)
        }
        return encode(image.cropped(to: extent), sourceData: data, preferHEIF: preferHEIF)
    }

    private static func smoothFaceSkin(
        in image: CIImage,
        smoothing: Double,
        texturePreservation: Double,
        blemishSoftening: Double
    ) -> CIImage {
        let request = VNDetectFaceLandmarksRequest()
        do {
            try VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
        } catch {
            return image
        }
        guard let faces = request.results, !faces.isEmpty,
              let mask = makeFaceSkinMask(faces: faces, extent: image.extent) else {
            return image
        }

        let extent = image.extent
        let effectiveStrength = smoothing * (1 - texturePreservation * 0.68)
        let radius = CGFloat(0.55 + effectiveStrength * 3.5)
        let softened = image.applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: radius
        ]).cropped(to: extent)

        var result = softened.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: mask
        ]).cropped(to: extent)

        if blemishSoftening > 0.001 {
            let cleaned = image.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": blemishSoftening * 0.055,
                "inputSharpness": 0.72
            ]).cropped(to: extent)
            result = cleaned.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: result,
                kCIInputMaskImageKey: mask
            ]).cropped(to: extent)
        }
        return result
    }

    private static func makeFaceSkinMask(
        faces: [VNFaceObservation],
        extent: CGRect
    ) -> CIImage? {
        let width = Int(extent.width.rounded(.down))
        let height = Int(extent.height.rounded(.down))
        guard width > 0, height > 0,
              let bitmap = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else {
            return nil
        }

        bitmap.setFillColor(CGColor(gray: 0, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))

        func imagePoint(_ point: CGPoint, in face: VNFaceObservation) -> CGPoint {
            let box = face.boundingBox
            return CGPoint(
                x: extent.minX + (box.minX + point.x * box.width) * extent.width,
                y: extent.minY + (box.minY + point.y * box.height) * extent.height
            )
        }

        func regionPath(_ region: VNFaceLandmarkRegion2D, face: VNFaceObservation) -> CGPath? {
            let points = region.normalizedPoints.map { imagePoint($0, in: face) }
            guard let first = points.first, points.count >= 3 else { return nil }
            let path = CGMutablePath()
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
            return path
        }

        for face in faces {
            guard let contour = face.landmarks?.faceContour,
                  let outline = regionPath(contour, face: face) else { continue }
            bitmap.addPath(outline)
            bitmap.fillPath()

            // Exclude eyes, eyebrows and lips so the filter protects expression
            // and the facial details people notice first.
            bitmap.setFillColor(CGColor(gray: 0, alpha: 1))
            let protected = [
                face.landmarks?.leftEye,
                face.landmarks?.rightEye,
                face.landmarks?.leftEyebrow,
                face.landmarks?.rightEyebrow,
                face.landmarks?.outerLips,
                face.landmarks?.innerLips
            ]
            for region in protected.compactMap({ $0 }) {
                if let path = regionPath(region, face: face) {
                    bitmap.addPath(path)
                    bitmap.fillPath()
                }
            }
            bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        }

        guard let cgMask = bitmap.makeImage() else { return nil }
        let translated = CIImage(cgImage: cgMask)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        return translated
            .applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: max(1, extent.width * 0.0012)
            ])
            .cropped(to: extent)
    }

    private static func addFilmGrain(to image: CIImage, amount: Double, extent: CGRect) -> CIImage {
        guard let random = CIFilter(name: "CIRandomGenerator")?.outputImage else {
            return image
        }
        let alpha = max(0, min(1, amount)) * 0.20
        let noise = random
            .cropped(to: extent)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 0,
                kCIInputContrastKey: 0.55
            ])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)
            ])
            .cropped(to: extent)
        return noise.applyingFilter("CISoftLightBlendMode", parameters: [
            kCIInputBackgroundImageKey: image
        ]).cropped(to: extent)
    }

    private static func encode(
        _ image: CIImage,
        sourceData: Data,
        preferHEIF: Bool
    ) -> Data? {
        let extent = image.extent.integral
        guard !extent.isEmpty,
              let cgImage = context.createCGImage(image.cropped(to: extent), from: extent) else {
            return nil
        }

        let output = NSMutableData()
        let type: UTType = preferHEIF ? .heic : .jpeg
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, type.identifier as CFString, 1, nil
        ) else { return nil }

        var properties: [CFString: Any] = [:]
        if let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
           let original = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            properties = original
        }
        properties[kCGImagePropertyOrientation] = 1
        properties[kCGImageDestinationLossyCompressionQuality] = 0.95
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    private static func bounded(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }
}
