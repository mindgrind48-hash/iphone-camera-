import AVFoundation
import Combine
import Photos
import SwiftUI
import UIKit

struct CameraLens: Identifiable, Hashable {
    let id: String
    let title: String
}

enum CameraManagerError: LocalizedError {
    case noCamera
    case cannotCreateInput
    case cannotAddInput
    case cannotAddOutput
    case captureFailed
    case photosPermissionDenied

    var errorDescription: String? {
        switch self {
        case .noCamera: return "No compatible camera was found."
        case .cannotCreateInput: return "The selected camera could not be opened."
        case .cannotAddInput: return "The camera input could not be added to the capture session."
        case .cannotAddOutput: return "The photo output could not be added to the capture session."
        case .captureFailed: return "The photograph could not be captured."
        case .photosPermissionDenied: return "Allow Gem Photography to add photos to your Photos library."
        }
    }
}

final class CameraManager: NSObject, ObservableObject {
    @Published var session = AVCaptureSession()
    @Published var statusMessage = "Preparing camera…"
    @Published var isCameraReady = false
    @Published var isCapturing = false
    @Published var isFrontCamera = false
    @Published var flashEnabled = false
    @Published var zoomFactor: CGFloat = 1
    @Published var availableLenses: [CameraLens] = []
    @Published var selectedLensID: String?
    @Published var latestPhoto: UIImage?
    @Published var manualISO: Double = 100
    @Published var manualShutter: Double = 1.0 / 120.0
    @Published var isoRange: ClosedRange<Double> = 25...1600
    @Published var shutterRange: ClosedRange<Double> = (1.0 / 8000.0)...(1.0 / 2.0)
    @Published var manualExposureEnabled = false

    private let sessionQueue = DispatchQueue(label: "com.gemphotography.camera.session", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private var currentInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var rearDevices: [AVCaptureDevice] = []
    private var photoDelegate: PhotoCaptureDelegate?
    private var didConfigureSession = false

    func start() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.configureAndStart()
                } else {
                    DispatchQueue.main.async {
                        self.statusMessage = "Camera access is required to take photographs."
                    }
                }
            }
        case .denied, .restricted:
            statusMessage = "Enable Camera access in iPhone Settings to use Gem Photography."
        @unknown default:
            statusMessage = "Camera permission status is unavailable."
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async {
                self.isCameraReady = false
            }
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                if !self.didConfigureSession {
                    try self.configureSession()
                }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                DispatchQueue.main.async {
                    self.isCameraReady = true
                    self.statusMessage = "Ready"
                }
            } catch {
                DispatchQueue.main.async {
                    self.isCameraReady = false
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func configureSession() throws {
        guard let device = Self.defaultBackCamera() else {
            throw CameraManagerError.noCamera
        }
        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            throw CameraManagerError.cannotCreateInput
        }

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CameraManagerError.cannotAddInput
        }
        session.addInput(input)

        guard session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            throw CameraManagerError.cannotAddOutput
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality

        currentInput = input
        currentDevice = device
        rearDevices = Self.discoverRearCameras()
        session.commitConfiguration()
        didConfigureSession = true
        publishCameraCapabilities(for: device)
    }

    private static func defaultBackCamera() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private static func discoverRearCameras() -> [AVCaptureDevice] {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
            mediaType: .video,
            position: .back
        )
        return discovery.devices
    }

    private func publishCameraCapabilities(for device: AVCaptureDevice) {
        let choices = rearDevices.map { CameraLens(id: $0.uniqueID, title: Self.lensTitle(for: $0)) }
            .sorted { Self.sortValue(for: $0.title) < Self.sortValue(for: $1.title) }
        DispatchQueue.main.async {
            self.isFrontCamera = device.position == .front
            self.selectedLensID = device.uniqueID
            self.availableLenses = device.position == .back ? choices : []
            self.zoomFactor = device.videoZoomFactor
            self.isoRange = Double(device.activeFormat.minISO)...Double(device.activeFormat.maxISO)
            let minimum = max(1.0 / 8000.0, device.activeFormat.minExposureDuration.seconds)
            let maximum = min(1.0 / 2.0, device.activeFormat.maxExposureDuration.seconds)
            self.shutterRange = min(minimum, maximum)...max(minimum, maximum)
            self.manualISO = min(max(Double(device.iso), self.isoRange.lowerBound), self.isoRange.upperBound)
            self.manualShutter = min(max(device.exposureDuration.seconds, self.shutterRange.lowerBound), self.shutterRange.upperBound)
            self.manualExposureEnabled = device.exposureMode == .custom
        }
    }

    private static func lensTitle(for device: AVCaptureDevice) -> String {
        switch device.deviceType {
        case .builtInUltraWideCamera: return "0.5×"
        case .builtInTelephotoCamera: return "4×"
        default: return "1×"
        }
    }

    private static func sortValue(for title: String) -> Int {
        if title == "0.5×" { return 0 }
        if title == "1×" { return 1 }
        return 2
    }

    func selectLens(id: String) {
        sessionQueue.async { [weak self] in
            guard let self,
                  !self.isFrontCamera,
                  let device = self.rearDevices.first(where: { $0.uniqueID == id }) else { return }
            self.replaceCameraInput(with: device)
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let targetPosition: AVCaptureDevice.Position = self.currentDevice?.position == .front ? .back : .front
            let device: AVCaptureDevice?
            if targetPosition == .front {
                device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            } else {
                device = Self.defaultBackCamera()
            }
            guard let device else {
                DispatchQueue.main.async { self.statusMessage = "The requested camera is unavailable." }
                return
            }
            self.replaceCameraInput(with: device)
        }
    }

    private func replaceCameraInput(with device: AVCaptureDevice) {
        do {
            let newInput = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            if let currentInput {
                session.removeInput(currentInput)
            }
            guard session.canAddInput(newInput) else {
                if let currentInput, session.canAddInput(currentInput) {
                    session.addInput(currentInput)
                }
                session.commitConfiguration()
                throw CameraManagerError.cannotAddInput
            }
            session.addInput(newInput)
            currentInput = newInput
            currentDevice = device
            session.commitConfiguration()
            publishCameraCapabilities(for: device)
            DispatchQueue.main.async {
                self.statusMessage = "Ready"
                self.flashEnabled = false
            }
        } catch {
            DispatchQueue.main.async {
                self.statusMessage = error.localizedDescription
            }
        }
    }

    func setZoom(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let minimum = device.minAvailableVideoZoomFactor
            let maximum = min(device.maxAvailableVideoZoomFactor, 15)
            let safeFactor = min(max(factor, minimum), maximum)
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = safeFactor
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.zoomFactor = safeFactor }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func focus(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                    if device.isFocusModeSupported(.autoFocus) {
                        device.focusMode = .autoFocus
                    }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
                device.unlockForConfiguration()
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func toggleFlash() {
        guard currentDevice?.hasFlash == true else {
            statusMessage = "Flash is not available on the selected camera."
            return
        }
        flashEnabled.toggle()
    }

    func setManualISO(_ value: Double) {
        applyManualExposure(iso: value, shutter: manualShutter)
    }

    func setManualShutter(_ value: Double) {
        applyManualExposure(iso: manualISO, shutter: value)
    }

    private func applyManualExposure(iso: Double, shutter: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isExposureModeSupported(.custom) else { return }
            let safeISO = min(max(iso, Double(device.activeFormat.minISO)), Double(device.activeFormat.maxISO))
            let minimum = device.activeFormat.minExposureDuration.seconds
            let maximum = device.activeFormat.maxExposureDuration.seconds
            let safeDuration = min(max(shutter, minimum), maximum)
            do {
                try device.lockForConfiguration()
                device.setExposureModeCustom(
                    duration: CMTime(seconds: safeDuration, preferredTimescale: 1_000_000_000),
                    iso: Float(safeISO),
                    completionHandler: nil
                )
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.manualISO = safeISO
                    self.manualShutter = safeDuration
                    self.manualExposureEnabled = true
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func useAutomaticExposure() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.manualExposureEnabled = false }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func capturePhoto() {
        guard isCameraReady, !isCapturing else { return }
        guard let device = currentDevice else { return }

        isCapturing = true
        statusMessage = "Capturing…"

        let settings = AVCapturePhotoSettings()
        if device.hasFlash {
            settings.flashMode = flashEnabled ? .on : .off
        }
        settings.photoQualityPrioritization = .quality

        let delegate = PhotoCaptureDelegate { [weak self] result in
            guard let self else { return }
            DispatchQueue.main.async {
                self.isCapturing = false
                switch result {
                case .success(let data):
                    if let image = UIImage(data: data) {
                        self.latestPhoto = image
                        self.statusMessage = "Saving photograph…"
                    }
                    self.savePhoto(data)
                case .failure(let error):
                    self.statusMessage = error.localizedDescription
                }
                self.photoDelegate = nil
            }
        }
        photoDelegate = delegate
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    private func savePhoto(_ data: Data) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard let self else { return }
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    self.statusMessage = CameraManagerError.photosPermissionDenied.localizedDescription
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }) { success, error in
                DispatchQueue.main.async {
                    self.statusMessage = success ? "Photograph saved to Photos" : (error?.localizedDescription ?? "Could not save photograph.")
                }
            }
        }
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Result<Data, Error>) -> Void

    init(completion: @escaping (Result<Data, Error>) -> Void) {
        self.completion = completion
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error {
            completion(.failure(error))
            return
        }
        guard let data = photo.fileDataRepresentation(), !data.isEmpty else {
            completion(.failure(CameraManagerError.captureFailed))
            return
        }
        completion(.success(data))
    }
}
