import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import UIKit

enum PhotoProcessor {
    private static let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3)
        ?? CGColorSpaceCreateDeviceRGB()
    private static let context = CIContext(options: [
        .useSoftwareRenderer: false,
        .workingColorSpace: displayColorSpace,
        .outputColorSpace: displayColorSpace
    ])
    private static let grainSource = CIFilter(name: "CIRandomGenerator")?.outputImage

    /// Shared processing for the Metal viewfinder and full-resolution exports.
    static func makeLivePreviewImage(
        source: CIImage,
        adjustments: PhotoAdjustments,
        beauty: BeautySettings,
        faceMask: CIImage?,
        previewAssistSettings: PreviewAssistSettings = PreviewAssistSettings()
    ) -> CIImage {
        var image = source
        if let faceMask,
           (beauty.skinSmoothing > 0.001 || beauty.blemishSoftening > 0.001) {
            image = applySkinSmoothing(to: image, settings: beauty, mask: faceMask)
        }
        image = applyColorAndStyle(to: image, adjustments: adjustments, skinMask: faceMask)
        return applyPreviewAssistOverlays(to: image, settings: previewAssistSettings)
    }

    private static func makeLuminanceMask(
        from image: CIImage,
        threshold: Double,
        thresholdScale: Double
    ) -> CIImage {
        let extent = image.extent
        let luminance = image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
            "inputGVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
            "inputBVector": CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
        ]).cropped(to: extent)

        let scale = CGFloat(max(1, thresholdScale))
        let normalizedThreshold = CapturePolicy.clamp(threshold, lower: 0, upper: 1)
        let bias = -normalizedThreshold * Double(scale)
        return luminance
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: scale, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: scale, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: scale, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
            ])
            .applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
            ])
            .cropped(to: extent)
    }

    private static func applyPreviewAssistOverlays(
        to source: CIImage,
        settings: PreviewAssistSettings
    ) -> CIImage {
        let extent = source.extent
        var image = source

        if settings.focusPeakingEnabled {
            let strength = CapturePolicy.previewAssistStrength(settings.focusPeakingStrength)
            if strength > 0.001 {
                // CIEdges is a practical edge-based focusing aid, not a physical
                // focus-plane/depth map. It is deliberately visible only in preview.
                let edges = image.applyingFilter("CIEdges", parameters: [
                    "inputIntensity": 2.0 + strength * 10.0
                ]).cropped(to: extent)
                let edgeMask = makeLuminanceMask(
                    from: edges,
                    threshold: 0.18 + (1 - strength) * 0.18,
                    thresholdScale: 12
                )
                let peakColor = CIImage(
                    color: CIColor(red: 0.10, green: 1.0, blue: 0.28, alpha: 0.82)
                ).cropped(to: extent)
                image = peakColor.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: image,
                    kCIInputMaskImageKey: edgeMask
                ]).cropped(to: extent)
            }
        }

        if settings.zebraEnabled {
            let threshold = CapturePolicy.previewZebraThreshold(settings.zebraThreshold)
            let highlightMask = makeLuminanceMask(
                from: image,
                threshold: threshold,
                thresholdScale: 24
            )
            let stripes = CIFilter.stripesGenerator()
            stripes.center = CGPoint(x: extent.midX, y: extent.midY)
            stripes.color0 = CIColor(red: 1.0, green: 0.82, blue: 0.10, alpha: 0.86)
            stripes.color1 = CIColor(red: 1.0, green: 0.82, blue: 0.10, alpha: 0.10)
            stripes.width = 12
            stripes.sharpness = 0.72
            if let pattern = stripes.outputImage?.cropped(to: extent) {
                image = pattern.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: image,
                    kCIInputMaskImageKey: highlightMask
                ]).cropped(to: extent)
            }
        }
        return image
    }

    private static func detectFaceSkinMask(in image: CIImage) -> CIImage? {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let faces = request.results, !faces.isEmpty else { return nil }
        return makeFaceSkinMask(faces: faces, extent: image.extent)
    }

    private static func applySkinSmoothing(
        to image: CIImage,
        settings: BeautySettings,
        mask: CIImage
    ) -> CIImage {
        let extent = image.extent
        let preservedTexture = CapturePolicy.normalizedEffectStrength(settings.texturePreservation)
        let effectiveStrength = CapturePolicy.effectiveSkinSmoothing(
            smoothing: settings.skinSmoothing,
            texturePreservation: preservedTexture
        )
        guard effectiveStrength > 0.001 || settings.blemishSoftening > 0.001 else { return image }

        let softened = image.applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: CGFloat(0.45 + effectiveStrength * 2.5)
        ]).cropped(to: extent)

        // Apply blur first, then restore a controlled amount of high-frequency detail
        // to that softened image. The face mask chooses this result only inside the
        // detected face-skin area; pixels outside the mask retain the original image.
        let textureRestored = softened.applyingFilter("CIUnsharpMask", parameters: [
            kCIInputRadiusKey: 1.0,
            kCIInputIntensityKey: preservedTexture * 0.75
        ]).cropped(to: extent)

        var result = textureRestored.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: mask
        ]).cropped(to: extent)

        if settings.blemishSoftening > 0.001 {
            let denoised = image.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": max(0, min(1, settings.blemishSoftening)) * 0.04,
                "inputSharpness": 0.72 + preservedTexture * 0.2
            ]).cropped(to: extent)
            result = denoised.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: result,
                kCIInputMaskImageKey: mask
            ]).cropped(to: extent)
        }
        return result
    }

    private static func applyColorAndStyle(
        to source: CIImage,
        adjustments: PhotoAdjustments,
        skinMask: CIImage?
    ) -> CIImage {
        var image = source
        let extent = source.extent

        image = image.applyingFilter("CIExposureAdjust", parameters: [
            kCIInputEVKey: max(-4, min(4, adjustments.exposure))
        ])

        if adjustments.highlights > 0.001 || adjustments.shadows > 0.001 {
            image = image.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": 1.0 - max(0, min(1, adjustments.highlights)) * 0.78,
                "inputShadowAmount": max(0, min(1, adjustments.shadows)) * 0.9
            ]).cropped(to: extent)
        }

        image = image.applyingFilter("CIColorControls", parameters: [
            kCIInputContrastKey: max(0.2, min(2.0, adjustments.contrast)),
            kCIInputSaturationKey: max(0, min(2.0, adjustments.saturation)),
            kCIInputBrightnessKey: 0.0
        ])
        image = image.applyingFilter("CIVibrance", parameters: [
            "inputAmount": max(-1.0, min(1.0, adjustments.vibrance))
        ])

        if abs(adjustments.warmth) > 0.001 || abs(adjustments.tint) > 0.001 {
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(
                    x: 6500 - max(-1, min(1, adjustments.warmth)) * 1800,
                    y: max(-1, min(1, adjustments.tint)) * 150
                )
            ]).cropped(to: extent)
        }

        if let skinMask, abs(adjustments.skinTone) > 0.001 {
            let skinAdjusted = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(
                    x: 6500 - max(-1, min(1, adjustments.skinTone)) * 700,
                    y: max(-1, min(1, adjustments.tint)) * 35
                )
            ]).cropped(to: extent)
            image = skinAdjusted.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: skinMask
            ]).cropped(to: extent)
        }

        if let skinMask, adjustments.skinRedness > 0.001 {
            let amount = max(0, min(1, adjustments.skinRedness))
            let reducedRed = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1.0 - amount * 0.10, y: amount * 0.025, z: 0, w: 0),
                "inputGVector": CIVector(x: amount * 0.04, y: 1.0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0)
            ]).cropped(to: extent)
            image = reducedRed.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: skinMask
            ]).cropped(to: extent)
        }

        let lookImage = apply(look: adjustments.look, to: image)
        let lookAmount = max(0, min(1, adjustments.lookIntensity))
        if lookAmount < 0.999 {
            let mask = CIImage(color: CIColor(red: lookAmount, green: lookAmount, blue: lookAmount, alpha: 1)).cropped(to: extent)
            image = lookImage.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: mask
            ]).cropped(to: extent)
        } else {
            image = lookImage.cropped(to: extent)
        }

        if let cubeData = adjustments.customLUTData,
           let dimension = adjustments.customLUTDimension,
           (2...64).contains(dimension),
           adjustments.customLUTIntensity > 0.001 {
            let transformed = image.applyingFilter("CIColorCube", parameters: [
                "inputCubeDimension": dimension,
                "inputCubeData": cubeData,
                "inputColorSpace": CGColorSpaceCreateDeviceRGB()
            ]).cropped(to: extent)
            let amount = max(0, min(1, adjustments.customLUTIntensity))
            let mask = CIImage(color: CIColor(red: amount, green: amount, blue: amount, alpha: 1)).cropped(to: extent)
            image = transformed.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: mask
            ]).cropped(to: extent)
        }

        if adjustments.texture > 0.001 {
            let detailed = image.applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: 1.15,
                kCIInputIntensityKey: CapturePolicy.normalizedEffectStrength(adjustments.texture) * 1.35
            ]).cropped(to: extent)
            if let skinMask {
                image = detailed.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: image,
                    kCIInputMaskImageKey: skinMask
                ]).cropped(to: extent)
            } else {
                // Detection fallback: retain a restrained global detail adjustment.
                image = detailed
            }
        }

        if adjustments.sharpness > 0.001 {
            image = image.applyingFilter("CISharpenLuminance", parameters: [
                kCIInputSharpnessKey: max(0, min(1, adjustments.sharpness))
            ]).cropped(to: extent)
        }

        if adjustments.glow > 0.001 {
            let bloom = image.applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: max(2, min(40, extent.width * 0.012)),
                kCIInputIntensityKey: max(0, min(1, adjustments.glow)) * 0.65
            ]).cropped(to: extent)
            let glowAmount = CapturePolicy.normalizedEffectStrength(adjustments.glow)
            let glowColor = CIColor(red: glowAmount, green: glowAmount, blue: glowAmount, alpha: 1)
            let mask = CIImage(color: glowColor).cropped(to: extent)
            image = bloom.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: mask
            ]).cropped(to: extent)
        }

        if adjustments.grainAmount > 0.001, let grainSource {
            let opacity = max(0, min(1, adjustments.grainAmount)) * 0.18
            let grain = grainSource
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
            ]).cropped(to: extent)
        }
        return image
    }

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

        let faceMask = (beauty.skinSmoothing > 0.001 ||
                        beauty.blemishSoftening > 0.001 ||
                        abs(adjustments.skinTone) > 0.001 ||
                        adjustments.skinRedness > 0.001 ||
                        adjustments.texture > 0.001)
            ? detectFaceSkinMask(in: image) : nil
        if let faceMask,
           (beauty.skinSmoothing > 0.001 || beauty.blemishSoftening > 0.001) {
            image = applySkinSmoothing(to: image, settings: beauty, mask: faceMask)
        }
        if beauty.backgroundBlur > 0.001 {
            image = applyPersonBackgroundBlur(in: image, strength: beauty.backgroundBlur)
        }
        image = applyColorAndStyle(to: image, adjustments: adjustments, skinMask: faceMask)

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

        // Keep source EXIF/TIFF/GPS fields when ImageIO exposes them.
        // The already-rotated output pixels use orientation 1.
        let sourceProperties = CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        var options = sourceProperties ?? [:]
        options[kCGImageDestinationLossyCompressionQuality] = 0.94
        options[kCGImagePropertyOrientation] = 1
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
        case .natural, .naturalReference:
            return image
        case .softPortrait:
            return image
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: 0.97,
                    kCIInputSaturationKey: 0.96
                ])
                .applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: 6350, y: 8)
                ])
        case .goldenGlow:
            return image
                .applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: 5750, y: 12)
                ])
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.06,
                    kCIInputContrastKey: 1.04
                ])
        case .film:
            return image
                .applyingFilter("CIPhotoEffectProcess")
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: 1.04,
                    kCIInputSaturationKey: 0.94
                ])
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

    static func makeFaceSkinMask(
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
