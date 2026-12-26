import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum PhotoProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func render(
        data: Data,
        adjustments: PhotoAdjustments,
        beauty: BeautySettings,
        preferHEIF: Bool
    ) -> Data? {
        guard var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        var extent = image.extent.integral
        guard !extent.isEmpty else { return nil }

        if let targetRatio = adjustments.aspectRatio.numericRatio, targetRatio > 0 {
            let sourceRatio = extent.width / extent.height
            var crop = extent
            if sourceRatio > targetRatio {
                let cropWidth = extent.height * targetRatio
                crop.origin.x = extent.midX - cropWidth / 2
                crop.size.width = cropWidth
            } else {
                let cropHeight = extent.width / targetRatio
                crop.origin.y = extent.midY - cropHeight / 2
                crop.size.height = cropHeight
            }
            extent = crop.integral
            image = image.cropped(to: extent)
        }

        if beauty.skinSmoothing > 0.001 {
            image = smoothDetectedFaces(in: image, settings: beauty)
        }

        image = image.applyingFilter("CIExposureAdjust", parameters: [
            kCIInputEVKey: adjustments.exposure
        ])
        image = image.applyingFilter("CIColorControls", parameters: [
            kCIInputContrastKey: max(0.2, min(2.0, adjustments.contrast)),
            kCIInputSaturationKey: max(0, min(2.0, adjustments.saturation)),
            kCIInputBrightnessKey: 0.0
        ])
        image = image.applyingFilter("CIVibrance", parameters: [
            "inputAmount": max(-1.0, min(1.0, adjustments.vibrance))
        ])

        if abs(adjustments.warmth) > 0.001 {
            let warmth = adjustments.warmth
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 6500 + warmth * 1800, y: warmth * 160)
            ])
        }

        image = apply(look: adjustments.look, to: image)

        if let cubeData = adjustments.customLUTData,
           let dimension = adjustments.customLUTDimension,
           (2...64).contains(dimension) {
            image = image.applyingFilter("CIColorCube", parameters: [
                "inputCubeDimension": dimension,
                "inputCubeData": cubeData,
                "inputColorSpace": CGColorSpaceCreateDeviceRGB()
            ]).cropped(to: extent)
        }

        if adjustments.sharpness > 0.001 {
            image = image.applyingFilter("CISharpenLuminance", parameters: [
                kCIInputSharpnessKey: max(0, min(1, adjustments.sharpness))
            ])
        }
        if adjustments.vignette > 0.001 {
            image = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: max(0, min(1.5, adjustments.vignette)),
                kCIInputRadiusKey: extent.width * 0.75
            ])
        }

        guard let cgImage = context.createCGImage(image.cropped(to: extent), from: extent) else {
            return nil
        }
        let output = NSMutableData()
        let type: UTType = preferHEIF ? .heic : .jpeg
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, type.identifier as CFString, 1, nil
        ) else { return nil }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.94,
            kCGImagePropertyOrientation: 1
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    static func parseCubeLUT(_ data: Data) -> (dimension: Int, data: Data)? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var dimension: Int?
        var domainMin = SIMD3<Double>(0, 0, 0)
        var domainMax = SIMD3<Double>(1, 1, 1)
        var values: [SIMD3<Float>] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.components(separatedBy: "#").first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !line.isEmpty else { continue }
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            guard let first = parts.first else { continue }

            switch first.uppercased() {
            case "TITLE":
                continue
            case "LUT_3D_SIZE":
                guard parts.count == 2, let size = Int(parts[1]), (2...64).contains(size) else {
                    return nil
                }
                dimension = size
            case "DOMAIN_MIN":
                guard parts.count == 4,
                      let x = Double(parts[1]), let y = Double(parts[2]), let z = Double(parts[3]) else {
                    return nil
                }
                domainMin = SIMD3(x, y, z)
            case "DOMAIN_MAX":
                guard parts.count == 4,
                      let x = Double(parts[1]), let y = Double(parts[2]), let z = Double(parts[3]) else {
                    return nil
                }
                domainMax = SIMD3(x, y, z)
            case "LUT_1D_SIZE":
                return nil
            default:
                guard parts.count == 3,
                      let red = Float(parts[0]), let green = Float(parts[1]), let blue = Float(parts[2]),
                      red.isFinite, green.isFinite, blue.isFinite else {
                    return nil
                }
                values.append(SIMD3(red, green, blue))
            }
        }

        guard let dimension,
              domainMin == SIMD3<Double>(0, 0, 0),
              domainMax == SIMD3<Double>(1, 1, 1),
              values.count == dimension * dimension * dimension else {
            return nil
        }

        var rgba = [Float]()
        rgba.reserveCapacity(values.count * 4)
        // .cube ordering: red changes fastest, then green, then blue.
        for value in values {
            rgba.append(value.x)
            rgba.append(value.y)
            rgba.append(value.z)
            rgba.append(1)
        }
        let cubeData = rgba.withUnsafeBufferPointer { Data(buffer: $0) }
        return (dimension, cubeData)
    }

    private static func apply(look: PhotoLook, to image: CIImage) -> CIImage {
        switch look {
        case .natural:
            return image
        case .vivid:
            return image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.18, kCIInputContrastKey: 1.06
            ])
        case .warm:
            return image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 7200, y: 12)
            ])
        case .cool:
            return image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 5600, y: -8)
            ])
        case .richContrast:
            return image.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1.22, kCIInputSaturationKey: 1.08
            ])
        case .cinematic:
            return image.applyingFilter("CIPhotoEffectProcess")
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.12])
        case .chrome:
            return image.applyingFilter("CIPhotoEffectChrome")
        case .faded:
            return image.applyingFilter("CIPhotoEffectFade")
        case .mono:
            return image.applyingFilter("CIPhotoEffectTonal")
        case .noir:
            return image.applyingFilter("CIPhotoEffectNoir")
        }
    }

    private static func smoothDetectedFaces(in image: CIImage, settings: BeautySettings) -> CIImage {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return image
        }
        guard let faces = request.results, !faces.isEmpty else { return image }

        let extent = image.extent
        var mask = CIImage(color: .black).cropped(to: extent)
        for face in faces {
            let bounds = face.boundingBox
            let insetX = bounds.width * 0.08
            let insetY = bounds.height * 0.08
            let faceRect = CGRect(
                x: extent.minX + (bounds.minX + insetX) * extent.width,
                y: extent.minY + (bounds.minY + insetY) * extent.height,
                width: (bounds.width - insetX * 2) * extent.width,
                height: (bounds.height - insetY * 2) * extent.height
            ).integral
            guard faceRect.width > 2, faceRect.height > 2 else { continue }

            let patch = CIImage(color: .white)
                .cropped(to: faceRect)
                .applyingFilter("CIGaussianBlur", parameters: [
                    kCIInputRadiusKey: max(8, faceRect.width * 0.055)
                ])
                .cropped(to: extent)
            mask = patch.applyingFilter("CIMaximumCompositing", parameters: [
                kCIInputBackgroundImageKey: mask
            ]).cropped(to: extent)
        }

        let strength = max(0, min(1, settings.skinSmoothing))
        guard strength > 0.001 else { return image }
        let blurRadius = CGFloat(0.5 + strength * (1.7 + (1 - settings.texturePreservation) * 2.2))
        let softened = image.applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: blurRadius
        ]).cropped(to: extent)
        let blended = softened.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: mask
        ]).cropped(to: extent)

        if settings.blemishSoftening > 0.001 {
            let detail = blended.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": settings.blemishSoftening * 0.08,
                "inputSharpness": 0.6
            ]).cropped(to: extent)
            return detail
        }
        return blended
    }
}
