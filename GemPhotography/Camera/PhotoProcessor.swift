import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import UIKit

enum PhotoProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func render(
        data: Data,
        adjustments: PhotoAdjustments,
        beauty: BeautySettings,
        preferHEIF: Bool,
        outputMegapixels: Int? = nil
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

        if beauty.skinSmoothing > 0.001 || beauty.blemishSoftening > 0.001 {
            image = smoothDetectedFaces(in: image, settings: beauty)
        }
        if beauty.backgroundBlur > 0.001 {
            image = applyPersonBackgroundBlur(in: image, strength: beauty.backgroundBlur)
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
        if adjustments.grainAmount > 0.001,
           let randomImage = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let opacity = max(0, min(1, adjustments.grainAmount)) * 0.22
            let grain = randomImage
                .cropped(to: extent)
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 0,
                    kCIInputContrastKey: 0.45
                ])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: opacity)
                ])
                .cropped(to: extent)
            image = grain.applyingFilter("CISoftLightBlendMode", parameters: [
                kCIInputBackgroundImageKey: image
            ]).cropped(to: extent)
        }

        if adjustments.vignette > 0.001 {
            image = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: max(0, min(1.5, adjustments.vignette)),
                kCIInputRadiusKey: extent.width * 0.75
            ])
        }

        if let outputMegapixels, outputMegapixels > 0 {
            let sourcePixels = extent.width * extent.height
            let targetPixels = Double(outputMegapixels) * 1_000_000
            if sourcePixels > 0, targetPixels < sourcePixels {
                let scale = sqrt(targetPixels / sourcePixels)
                image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
        }
        let renderExtent = image.extent.integral
        guard let cgImage = context.createCGImage(image.cropped(to: renderExtent), from: renderExtent) else {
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

    static func preview(data: Data, maxDimension: CGFloat = 1400) -> UIImage? {
        guard var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        let extent = image.extent.integral
        guard !extent.isEmpty else { return nil }
        let longest = max(extent.width, extent.height)
        if longest > maxDimension {
            let scale = maxDimension / longest
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let outputExtent = image.extent.integral
        guard let cgImage = context.createCGImage(image, from: outputExtent) else { return nil }
        return UIImage(cgImage: cgImage)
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

    private static func applyPersonBackgroundBlur(in image: CIImage, strength: Double) -> CIImage {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return image
        }
        guard let observation = request.results?.first else { return image }

        let extent = image.extent
        let rawMask = CIImage(cvPixelBuffer: observation.pixelBuffer)
        guard rawMask.extent.width > 0, rawMask.extent.height > 0 else { return image }
        let alignedMask = rawMask
            .transformed(by: CGAffineTransform(
                scaleX: extent.width / rawMask.extent.width,
                y: extent.height / rawMask.extent.height
            ))
            .cropped(to: extent)
        let featheredMask = alignedMask
            .applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: max(1, strength * 8)
            ])
            .cropped(to: extent)
        let blurredBackground = image
            .applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: max(1, strength * 28)
            ])
            .cropped(to: extent)

        // White segmentation pixels preserve the subject; black pixels use the blurred background.
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: blurredBackground,
            kCIInputMaskImageKey: featheredMask
        ]).cropped(to: extent)
    }

    private static func smoothDetectedFaces(in image: CIImage, settings: BeautySettings) -> CIImage {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return image
        }
        guard let faces = request.results, !faces.isEmpty,
              let mask = makeFaceSkinMask(faces: faces, extent: image.extent) else {
            return image
        }

        let extent = image.extent
        let strength = max(0, min(1, settings.skinSmoothing))
        guard strength > 0.001 else { return image }

        // More texture preservation reduces both blur strength and radius.
        let preservedTexture = max(0, min(1, settings.texturePreservation))
        let effectiveStrength = strength * (1 - preservedTexture * 0.65)
        let blurRadius = CGFloat(0.6 + effectiveStrength * 3.2)
        let softened = image.applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: blurRadius
        ]).cropped(to: extent)
        var result = softened.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: mask
        ]).cropped(to: extent)

        if settings.blemishSoftening > 0.001 {
            let denoised = image.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": max(0, min(1, settings.blemishSoftening)) * 0.06,
                "inputSharpness": 0.65
            ]).cropped(to: extent)
            result = denoised.applyingFilter("CIBlendWithMask", parameters: [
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
              let context = CGContext(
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

        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 1, alpha: 1))

        func imagePoint(_ point: CGPoint, in face: VNFaceObservation) -> CGPoint {
            let box = face.boundingBox
            return CGPoint(
                x: (box.minX + point.x * box.width) * extent.width,
                y: (box.minY + point.y * box.height) * extent.height
            )
        }

        func path(for region: VNFaceLandmarkRegion2D, face: VNFaceObservation) -> CGPath? {
            let points = region.normalizedPoints.map { imagePoint($0, in: face) }
            guard let first = points.first, points.count >= 3 else { return nil }
            let result = CGMutablePath()
            result.move(to: first)
            for point in points.dropFirst() { result.addLine(to: point) }
            result.closeSubpath()
            return result
        }

        for face in faces {
            guard let contour = face.landmarks?.faceContour,
                  let facePath = path(for: contour, face: face) else {
                continue
            }
            context.addPath(facePath)
            context.fillPath()

            // Keep fine facial features sharp rather than blurring eyes, brows, or lips.
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            let protectedRegions = [
                face.landmarks?.leftEye,
                face.landmarks?.rightEye,
                face.landmarks?.leftEyebrow,
                face.landmarks?.rightEyebrow,
                face.landmarks?.outerLips,
                face.landmarks?.innerLips
            ]
            for region in protectedRegions.compactMap({ $0 }) {
                if let regionPath = path(for: region, face: face) {
                    context.addPath(regionPath)
                    context.fillPath()
                }
            }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
        }

        guard let cgImage = context.makeImage() else { return nil }
        let baseMask = CIImage(cgImage: cgImage)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        return baseMask
            .applyingFilter("CIGaussianBlur", parameters: [
                kCIInputRadiusKey: max(1, extent.width * 0.0015)
            ])
            .cropped(to: extent)
    }
}
