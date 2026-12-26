import AVFoundation
import CoreImage
import CoreVideo
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import Vision

/// One-frame, latest-value preview processor. It never builds an unbounded frame queue.
final class LivePreviewProcessor {
    private let lock = NSLock()
    private var previewConsumerCount = 0
    private var latestImage: CIImage?
    private var adjustments = PhotoAdjustments()
    private var beauty = BeautySettings()
    private var previewAssistSettings = PreviewAssistSettings()
    private var cachedFaceMask: CIImage?
    private var frameCount = 0
    private var faceMaskGeneration = 0
    private var faceMaskNeedsRefresh = true
    private let analysisContext = CIContext(options: [.cacheIntermediates: false])

    func registerPreviewConsumer() {
        lock.lock()
        previewConsumerCount += 1
        lock.unlock()
    }

    func unregisterPreviewConsumer() {
        lock.lock()
        previewConsumerCount = max(0, previewConsumerCount - 1)
        lock.unlock()
    }

    private static func requiresFaceMask(
        adjustments: PhotoAdjustments,
        beauty: BeautySettings
    ) -> Bool {
        beauty.skinSmoothing > 0.001 ||
        beauty.blemishSoftening > 0.001 ||
        abs(adjustments.skinTone) > 0.001 ||
        adjustments.skinRedness > 0.001 ||
        adjustments.texture > 0.001
    }

    func update(adjustments: PhotoAdjustments, beauty: BeautySettings) {
        lock.lock()
        let previouslyNeeded = Self.requiresFaceMask(
            adjustments: self.adjustments,
            beauty: self.beauty
        )
        let currentlyNeeded = Self.requiresFaceMask(
            adjustments: adjustments,
            beauty: beauty
        )
        if CapturePolicy.shouldInvalidateFaceMask(
            previouslyNeeded: previouslyNeeded,
            currentlyNeeded: currentlyNeeded
        ) {
            faceMaskGeneration &+= 1
            cachedFaceMask = nil
            faceMaskNeedsRefresh = currentlyNeeded
        }
        self.adjustments = adjustments
        self.beauty = beauty
        lock.unlock()
    }

    /// Called after changing the active camera/lens so a mask from the previous
    /// field of view cannot be painted over the new viewfinder.
    func invalidateFaceMask() {
        lock.lock()
        faceMaskGeneration &+= 1
        cachedFaceMask = nil
        faceMaskNeedsRefresh = true
        lock.unlock()
    }

    func updatePreviewAssistSettings(_ settings: PreviewAssistSettings) {
        lock.lock()
        previewAssistSettings = settings
        lock.unlock()
    }

    func process(pixelBuffer: CVPixelBuffer) {
        lock.lock()
        let hasVisibleConsumer = previewConsumerCount > 0
        lock.unlock()
        guard hasVisibleConsumer else { return }

        let input = CIImage(cvPixelBuffer: pixelBuffer)
        guard !input.extent.isEmpty else { return }

        // Cap the preview before allocating a face mask. This avoids constructing
        // a temporary full-resolution grayscale surface for a viewfinder image.
        let previewScale = CapturePolicy.previewScale(
            width: Double(input.extent.width),
            height: Double(input.extent.height),
            maxDimension: 1920
        )
        let previewImage = previewScale < 1
            ? input.transformed(by: CGAffineTransform(
                scaleX: CGFloat(previewScale),
                y: CGFloat(previewScale)
            ))
            : input

        lock.lock()
        frameCount += 1
        let currentAdjustments = adjustments
        let currentBeauty = beauty
        let currentPreviewAssistSettings = previewAssistSettings
        let maskGeneration = faceMaskGeneration
        let shouldRefreshMask = faceMaskNeedsRefresh ||
            CapturePolicy.shouldRefreshFaceMask(frameNumber: frameCount, interval: 8)
        if shouldRefreshMask {
            faceMaskNeedsRefresh = false
        }
        var faceMask = cachedFaceMask
        lock.unlock()

        let wantsFaceMask = Self.requiresFaceMask(
            adjustments: currentAdjustments,
            beauty: currentBeauty
        )

        if wantsFaceMask && shouldRefreshMask {
            // Run Vision on a 960px-max copy, then create its mask directly at the
            // 1920px-max preview extent so mask and preview already have matching size.
            let analysisScale = CapturePolicy.previewScale(
                width: Double(input.extent.width),
                height: Double(input.extent.height),
                maxDimension: 960
            )
            let analysisImage = analysisScale < 1
                ? input.transformed(by: CGAffineTransform(
                    scaleX: CGFloat(analysisScale),
                    y: CGFloat(analysisScale)
                ))
                : input
            let analysisCGImage = analysisContext.createCGImage(analysisImage, from: analysisImage.extent)
            let request = VNDetectFaceLandmarksRequest()
            let refreshedMask: CIImage?
            do {
                if let analysisCGImage {
                    try VNImageRequestHandler(cgImage: analysisCGImage, options: [:]).perform([request])
                }
                if let faces = request.results, !faces.isEmpty {
                    refreshedMask = PhotoProcessor.makeFaceSkinMask(
                        faces: faces,
                        extent: previewImage.extent
                    )
                } else {
                    refreshedMask = nil
                }
            } catch {
                refreshedMask = nil
            }
            lock.lock()
            if faceMaskGeneration == maskGeneration {
                faceMask = refreshedMask
                cachedFaceMask = refreshedMask
            } else {
                // The camera or effect mode changed during Vision analysis.
                // Never publish a mask generated for an obsolete camera frame.
                faceMask = nil
            }
            lock.unlock()
        } else if !wantsFaceMask {
            faceMask = nil
            lock.lock()
            cachedFaceMask = nil
            lock.unlock()
        }

        // The original camera frame remains untouched for capture and saving.
        let processed = PhotoProcessor.makeLivePreviewImage(
            source: previewImage,
            adjustments: currentAdjustments,
            beauty: currentBeauty,
            faceMask: faceMask,
            previewAssistSettings: currentPreviewAssistSettings
        )
        lock.lock()
        latestImage = processed
        lock.unlock()
    }

    func currentImage() -> CIImage? {
        lock.lock()
        defer { lock.unlock() }
        return latestImage
    }

    func reset() {
        lock.lock()
        latestImage = nil
        cachedFaceMask = nil
        frameCount = 0
        faceMaskGeneration &+= 1
        faceMaskNeedsRefresh = true
        lock.unlock()
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let processor: LivePreviewProcessor
    let isFrontCamera: Bool
    let previewAssistSettings: PreviewAssistSettings
    let onRenderedFPS: (Double) -> Void
    let onFocus: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(processor: processor, onFocus: onFocus, onRenderedFPS: onRenderedFPS)
    }

    func makeUIView(context: Context) -> PreviewContainerView {
        processor.updatePreviewAssistSettings(previewAssistSettings)
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.opacity = 1
        configurePreviewConnection(view.previewLayer.connection)

        if let metalDevice = MTLCreateSystemDefaultDevice() {
            let metalView = MTKView(frame: .zero, device: metalDevice)
            metalView.translatesAutoresizingMaskIntoConstraints = false
            metalView.colorPixelFormat = .bgra8Unorm
            // MTKView.colorspace is macOS-only. Display P3 is applied at
            // CIContext.render(_:to:commandBuffer:bounds:colorSpace:) below.
            metalView.framebufferOnly = false
            metalView.enableSetNeedsDisplay = false
            metalView.isPaused = false
            metalView.preferredFramesPerSecond = 30
            metalView.clearColor = MTLClearColorMake(0, 0, 0, 0)
            metalView.backgroundColor = .clear
            metalView.isOpaque = false
            metalView.layer.isOpaque = false
            metalView.isUserInteractionEnabled = false
            metalView.delegate = context.coordinator
            let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3)
                ?? CGColorSpaceCreateDeviceRGB()
            if let metalLayer = metalView.layer as? CAMetalLayer {
                metalLayer.colorspace = displayColorSpace
                metalLayer.isOpaque = false
            }
            if context.coordinator.attach(device: metalDevice) {
                context.coordinator.registerPreviewConsumer()
                view.addSubview(metalView)
                NSLayoutConstraint.activate([
                    metalView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    metalView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                    metalView.topAnchor.constraint(equalTo: view.topAnchor),
                    metalView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
                ])
            } else {
                view.previewLayer.opacity = 1
            }
        } else {
            view.previewLayer.opacity = 1
        }

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        configurePreviewConnection(uiView.previewLayer.connection)
        processor.updatePreviewAssistSettings(previewAssistSettings)
        context.coordinator.updateProcessor(processor)
        context.coordinator.onFocus = onFocus
        context.coordinator.onRenderedFPS = onRenderedFPS
        if uiView.subviews.isEmpty {
            uiView.previewLayer.opacity = 1
        }
    }

    static func dismantleUIView(
        _ uiView: PreviewContainerView,
        coordinator: Coordinator
    ) {
        coordinator.unregisterPreviewConsumer()
    }

    private func configurePreviewConnection(_ connection: AVCaptureConnection?) {
        guard let connection else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isFrontCamera
        }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var processor: LivePreviewProcessor
        var onFocus: (CGPoint) -> Void
        var onRenderedFPS: (Double) -> Void
        private var ciContext: CIContext?
        private var commandQueue: MTLCommandQueue?
        private var hasMetalRenderer = false
        private var hasRegisteredPreviewConsumer = false
        private var renderedFrames = 0
        private var fpsWindowStart = Date.timeIntervalSinceReferenceDate
        private let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

        init(
            processor: LivePreviewProcessor,
            onFocus: @escaping (CGPoint) -> Void,
            onRenderedFPS: @escaping (Double) -> Void
        ) {
            self.processor = processor
            self.onFocus = onFocus
            self.onRenderedFPS = onRenderedFPS
        }

        @discardableResult
        func attach(device: MTLDevice) -> Bool {
            guard let queue = device.makeCommandQueue() else { return false }
            let context = CIContext(mtlDevice: device, options: [
                .cacheIntermediates: false,
                .workingColorSpace: colorSpace
            ])
            guard context != nil else { return false }
            ciContext = context
            commandQueue = queue
            hasMetalRenderer = true
            return true
        }

        func registerPreviewConsumer() {
            guard hasMetalRenderer, !hasRegisteredPreviewConsumer else { return }
            processor.registerPreviewConsumer()
            hasRegisteredPreviewConsumer = true
        }

        func unregisterPreviewConsumer() {
            guard hasRegisteredPreviewConsumer else { return }
            processor.unregisterPreviewConsumer()
            hasRegisteredPreviewConsumer = false
        }

        func updateProcessor(_ newProcessor: LivePreviewProcessor) {
            guard processor !== newProcessor else { return }
            unregisterPreviewConsumer()
            processor = newProcessor
            registerPreviewConsumer()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let image = processor.currentImage(),
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer(),
                  let ciContext else { return }

            let target = CGRect(
                x: 0,
                y: 0,
                width: drawable.texture.width,
                height: drawable.texture.height
            )
            guard let displayImage = aspectFill(image, into: target) else { return }
            ciContext.render(
                displayImage,
                to: drawable.texture,
                commandBuffer: commandBuffer,
                bounds: target,
                colorSpace: colorSpace
            )
            commandBuffer.present(drawable)
            commandBuffer.commit()

            renderedFrames += 1
            let now = Date.timeIntervalSinceReferenceDate
            let elapsed = now - fpsWindowStart
            if elapsed >= 1 {
                let measuredFPS = Double(renderedFrames) / elapsed
                renderedFrames = 0
                fpsWindowStart = now
                onRenderedFPS(measuredFPS)
            }
        }

        private func aspectFill(_ image: CIImage, into target: CGRect) -> CIImage? {
            let extent = image.extent
            guard extent.width > 0, extent.height > 0,
                  target.width > 0, target.height > 0 else { return nil }

            let normalized = image.transformed(by: CGAffineTransform(
                translationX: -extent.minX,
                y: -extent.minY
            ))
            let scale = max(target.width / extent.width, target.height / extent.height)
            let scaled = normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let crop = CGRect(
                x: (scaled.extent.width - target.width) / 2,
                y: (scaled.extent.height - target.height) / 2,
                width: target.width,
                height: target.height
            )
            return scaled
                .cropped(to: crop)
                .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? PreviewContainerView else { return }
            let layerPoint = recognizer.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: layerPoint)
            onFocus(devicePoint)
        }
    }
}

final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}
