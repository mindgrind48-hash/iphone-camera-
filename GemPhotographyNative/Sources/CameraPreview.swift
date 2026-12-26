import AVFoundation
import SwiftUI
import UIKit

struct NativeCameraPreview: UIViewRepresentable {
    @ObservedObject var camera: CameraCaptureService

    func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera)
    }

    func makeUIView(context: Context) -> NativePreviewView {
        let view = NativePreviewView()
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspectFill
        let coordinator = context.coordinator
        view.didMoveIntoWindow = { [weak view, weak coordinator] in
            guard let view, let coordinator else { return }
            coordinator.bind(
                device: camera.activeDevice,
                previewLayer: view.previewLayer,
                previewView: view
            )
            coordinator.updateMirroring(
                isFrontCamera: camera.isFrontCamera,
                mirrorFrontPhotos: camera.mirrorFrontPhotos,
                previewLayer: view.previewLayer
            )
        }

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: NativePreviewView, context: Context) {
        if uiView.previewLayer.session !== camera.session {
            uiView.previewLayer.session = camera.session
        }
        context.coordinator.bind(
            device: camera.activeDevice,
            previewLayer: uiView.previewLayer,
            previewView: uiView
        )
        context.coordinator.updateMirroring(
            isFrontCamera: camera.isFrontCamera,
            mirrorFrontPhotos: camera.mirrorFrontPhotos,
            previewLayer: uiView.previewLayer
        )
    }

    static func dismantleUIView(_ uiView: NativePreviewView, coordinator: Coordinator) {
        coordinator.invalidate()
    }

    final class Coordinator: NSObject {
        private weak var camera: CameraCaptureService?
        private weak var previewLayer: AVCaptureVideoPreviewLayer?
        private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
        private var previewAngleObservation: NSKeyValueObservation?
        private var captureAngleObservation: NSKeyValueObservation?
        private var observedDeviceID: String?
        private var lastMirroringState: (isFront: Bool, mirrorPhoto: Bool)?

        init(camera: CameraCaptureService) {
            self.camera = camera
        }

        func bind(
            device: AVCaptureDevice?,
            previewLayer: AVCaptureVideoPreviewLayer,
            previewView: NativePreviewView
        ) {
            self.previewLayer = previewLayer
            // Apple requires the preview layer to be attached to its view hierarchy
            // before its rotation coordinator is created.
            guard previewView.window != nil,
                  let device,
                  device.uniqueID != observedDeviceID else { return }

            previewAngleObservation?.invalidate()
            captureAngleObservation?.invalidate()
            observedDeviceID = device.uniqueID

            let coordinator = AVCaptureDevice.RotationCoordinator(
                device: device,
                previewLayer: previewLayer
            )
            rotationCoordinator = coordinator

            // Apply both initial angles before observing changes. This avoids a
            // transient landscape/portrait mismatch on first presentation and
            // when switching between front and rear cameras.
            let initialPreviewAngle = coordinator.videoRotationAngleForHorizonLevelPreview
            if let connection = previewLayer.connection,
               connection.isVideoRotationAngleSupported(initialPreviewAngle) {
                connection.videoRotationAngle = initialPreviewAngle
            }
            camera?.setCaptureRotationAngle(coordinator.videoRotationAngleForHorizonLevelCapture)

            previewAngleObservation = coordinator.observe(
                \.videoRotationAngleForHorizonLevelPreview,
                options: [.new]
            ) { [weak previewLayer] _, change in
                guard let angle = change.newValue else { return }
                DispatchQueue.main.async {
                    guard let connection = previewLayer?.connection,
                          connection.isVideoRotationAngleSupported(angle) else { return }
                    connection.videoRotationAngle = angle
                }
            }

            captureAngleObservation = coordinator.observe(
                \.videoRotationAngleForHorizonLevelCapture,
                options: [.new]
            ) { [weak camera] _, change in
                guard let angle = change.newValue else { return }
                camera?.setCaptureRotationAngle(angle)
            }
        }

        func updateMirroring(
            isFrontCamera: Bool,
            mirrorFrontPhotos: Bool,
            previewLayer: AVCaptureVideoPreviewLayer
        ) {
            let changed = lastMirroringState.map {
                $0.isFront != isFrontCamera || $0.mirrorPhoto != mirrorFrontPhotos
            } ?? true
            guard changed else { return }
            lastMirroringState = (isFrontCamera, mirrorFrontPhotos)

            if let connection = previewLayer.connection,
               connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = isFrontCamera
            }
            camera?.setMirrorFrontPhotos(mirrorFrontPhotos)
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let previewLayer,
                  let camera,
                  let previewView = recognizer.view else { return }
            // NativePreviewView uses AVCaptureVideoPreviewLayer as its backing layer,
            // so the view's local point and the backing layer's local point align.
            let viewPoint = recognizer.location(in: previewView)
            let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: viewPoint)
            camera.focusAndExpose(at: devicePoint)
        }

        func invalidate() {
            previewAngleObservation?.invalidate()
            captureAngleObservation?.invalidate()
            rotationCoordinator = nil
            observedDeviceID = nil
        }
    }
}

final class NativePreviewView: UIView {
    var didMoveIntoWindow: (() -> Void)?

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        didMoveIntoWindow?()
    }
}
