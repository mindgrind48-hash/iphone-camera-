import AVFoundation
import Combine
import CoreImage
import CoreVideo
import Photos
import SwiftUI
import UIKit

final class CameraCaptureService: NSObject, ObservableObject {
    @Published private(set) var session = AVCaptureSession()
    @Published private(set) var activeDevice: AVCaptureDevice?
    @Published private(set) var isCameraReady = false
    @Published private(set) var isCapturing = false
    @Published private(set) var isRecording = false
    @Published private(set) var isFrontCamera = false
    @Published private(set) var availablePhotoFormats: [NativePhotoFormat] = [.heif, .jpeg]
    @Published private(set) var availableMegapixels: [Int] = [12, 24, 48]
    @Published private(set) var availableVideoFrameRates: [Int] = [30]
    @Published private(set) var zoomStops: [Double] = [1]
    @Published private(set) var maximumZoom: Double = 1
    @Published private(set) var minimumZoom: Double = 1
    @Published private(set) var actualMegapixels = 12
    @Published private(set) var isFlashAvailable = false
    @Published private(set) var isLivePhotoAvailable = false
    @Published private(set) var isPortraitDepthAvailable = false
    @Published private(set) var histogram: [Double] = Array(repeating: 0, count: 32)
    @Published private(set) var latestPhoto: UIImage?
    @Published private(set) var countdown: Int?
    @Published var statusMessage = "Preparing camera…"

    @Published var captureMode: NativeCaptureMode = .photo
    @Published var photoFormat: NativePhotoFormat = .heif
    @Published var photoAspect: NativePhotoAspect = .fourThree
    @Published var flashMode: NativeFlashMode = .off
    @Published var timer: NativeTimer = .off
    @Published var burstMode: NativeBurstMode = .off
    @Published var livePhotoEnabled = false
    @Published var gridEnabled = false
    @Published var levelEnabled = true
    @Published var histogramEnabled = false
    @Published var mirrorFrontPhotos = false
    @Published var zoomFactor: Double = 1
    @Published var selectedMegapixels = 24
    @Published var exposureBias: Double = 0
    @Published var minimumExposureBias: Double = -2
    @Published var maximumExposureBias: Double = 2
    @Published var manualExposureEnabled = false
    @Published var iso: Double = 100
    @Published var minimumISO: Double = 25
    @Published var maximumISO: Double = 1600
    @Published var shutterSeconds: Double = 1.0 / 120.0
    @Published var minimumShutterSeconds: Double = 1.0 / 8000.0
    @Published var maximumShutterSeconds: Double = 1.0 / 2.0
    @Published var manualFocusEnabled = false
    @Published var focusPosition: Double = 0.5
    @Published var whiteBalanceKelvin: Double = 5600
    @Published var whiteBalanceTint: Double = 0
    @Published var manualWhiteBalanceEnabled = false
    @Published var apertureLabel = "ƒ/1.78"
    @Published var videoFrameRate = 30
    @Published var videoResolution: NativeVideoResolution = .fourK
    @Published var photoEffects = NativePhotoEffects()

    var previewAspectRatio: CGFloat {
        if captureMode == .video {
            return NativePhotoAspect.sixteenNine.ratio
        }
        if captureMode == .portrait || livePhotoEnabled {
            return NativePhotoAspect.fourThree.ratio
        }
        return photoAspect.ratio
    }

    var canSelectPhotoAspect: Bool {
        captureMode == .photo && !livePhotoEnabled
    }

    private let sessionQueue = DispatchQueue(label: "com.mindgrind48.gemphotographynative.session", qos: .userInitiated)
    private let analysisQueue = DispatchQueue(label: "com.mindgrind48.gemphotographynative.analysis", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private var currentInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var photoDelegates: [Int64: NativePhotoCaptureDelegate] = [:]
    private var selectedPhotoDimensions: CMVideoDimensions?
    private var requestedCaptureAngle: CGFloat = 0
    private var countdownWorkItem: DispatchWorkItem?
    private var burstShotsRemaining = 0
    private var burstSessionActive = false
    private var preferences = NativeCameraPreferences()
    private var didConfigureSession = false

    override init() {
        super.init()
        restorePreferences()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.configureAndStart()
                } else {
                    DispatchQueue.main.async { self.statusMessage = "Allow camera access in Settings to use Gem Photography." }
                }
            }
        case .denied, .restricted:
            statusMessage = "Allow camera access in Settings to use Gem Photography."
        @unknown default:
            statusMessage = "Camera permission is unavailable."
        }
    }

    func stop() {
        countdownWorkItem?.cancel()
        burstSessionActive = false
        burstShotsRemaining = 0
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isCameraReady = false }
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
                if let device = self.currentDevice {
                    DispatchQueue.main.async {
                        self.isCameraReady = true
                        self.statusMessage = "Ready"
                        self.publishCapabilities(for: device)
                    }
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
        guard let device = Self.defaultCamera(position: .back) else {
            throw NativeCameraError.noCamera
        }
        let input = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw NativeCameraError.cannotAddCamera
        }
        session.addInput(input)
        currentInput = input
        currentDevice = device

        // Apply the saved Video preset only after the camera input is attached;
        // canSetSessionPreset may return false before the session has an input.
        let initialMode = NativeCaptureMode(rawValue: preferences.selectedMode) ?? .photo
        let initialPreset = initialMode == .video ? videoResolution.sessionPreset : .photo
        if session.canSetSessionPreset(initialPreset) {
            session.sessionPreset = initialPreset
        }

        guard session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            throw NativeCameraError.cannotAddPhotoOutput
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality
        if photoOutput.isAppleProRAWSupported {
            photoOutput.isAppleProRAWEnabled = true
        }
        if photoOutput.isDepthDataDeliverySupported {
            photoOutput.isDepthDataDeliveryEnabled = true
        }
        if photoOutput.isPortraitEffectsMatteDeliverySupported {
            photoOutput.isPortraitEffectsMatteDeliveryEnabled = true
        }
        configurePhotoDimensions(for: device)

        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }

        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        ]
        if session.canAddOutput(videoDataOutput) {
            session.addOutput(videoDataOutput)
            videoDataOutput.setSampleBufferDelegate(self, queue: analysisQueue)
        }

        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            addAudioInputIfNeeded()
        }
        if photoOutput.isLivePhotoCaptureSupported,
           preferences.livePhotoEnabled,
           audioInput != nil {
            photoOutput.isLivePhotoCaptureEnabled = true
            photoOutput.isLivePhotoAutoTrimmingEnabled = true
        }

        session.commitConfiguration()
        didConfigureSession = true
    }

    private static func defaultCamera(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        if position == .back {
            return AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        return AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    private func configurePhotoDimensions(for device: AVCaptureDevice) {
        let dimensions = device.activeFormat.supportedMaxPhotoDimensions
        guard !dimensions.isEmpty else {
            selectedPhotoDimensions = nil
            return
        }
        let preferred = dimensions.max {
            Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height)
        }
        selectedPhotoDimensions = preferred
        if let preferred {
            photoOutput.maxPhotoDimensions = preferred
        }
    }

    private func publishCapabilities(for device: AVCaptureDevice) {
        let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
        let codecs = Set(photoOutput.availablePhotoCodecTypes)
        var formats: [NativePhotoFormat] = []
        if codecs.contains(.hevc) { formats.append(.heif) }
        if codecs.contains(.jpeg) { formats.append(.jpeg) }
        let hasBayer = rawTypes.contains(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
        let hasProRAW = photoOutput.isAppleProRAWSupported &&
            rawTypes.contains(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
        if hasBayer {
            formats.append(.bayerRAW)
            if codecs.contains(.hevc) { formats.append(.rawPlusHEIF) }
        }
        if hasProRAW { formats.append(.appleProRAW) }
        if formats.isEmpty { formats = [.jpeg] }

        let dimensions = device.activeFormat.supportedMaxPhotoDimensions
        let megapixels = Array(Set(dimensions.map {
            NativeCameraPolicy.megapixels(width: Int($0.width), height: Int($0.height))
        })).filter { $0 > 0 }.sorted()
        let videoFrameRates = Array(Set(device.activeFormat.videoSupportedFrameRateRanges.flatMap {
            NativeCameraPolicy.videoFrameRateOptions(
                minimum: $0.minFrameRate,
                maximum: $0.maxFrameRate
            )
        })).sorted()
        let minimumZoom = Double(device.minAvailableVideoZoomFactor)
        let maximumZoom = Double(device.maxAvailableVideoZoomFactor)
        let stops = NativeCameraPolicy.zoomStops(minimum: minimumZoom, maximum: maximumZoom)
        let flashAvailable = device.hasFlash && !photoOutput.supportedFlashModes.isEmpty
        let liveAvailable = photoOutput.isLivePhotoCaptureSupported
        let liveEnabled = photoOutput.isLivePhotoCaptureEnabled
        let hasAudioInput = audioInput != nil
        let portraitAvailable = photoOutput.isDepthDataDeliverySupported ||
            photoOutput.isPortraitEffectsMatteDeliverySupported

        DispatchQueue.main.async {
            self.activeDevice = device
            self.isFrontCamera = device.position == .front
            self.availablePhotoFormats = formats
            self.availableMegapixels = megapixels.isEmpty ? [12] : megapixels
            self.availableVideoFrameRates = videoFrameRates.isEmpty ? [30] : videoFrameRates
            if !self.availableVideoFrameRates.contains(self.videoFrameRate) {
                self.videoFrameRate = self.availableVideoFrameRates.contains(30)
                    ? 30 : (self.availableVideoFrameRates.last ?? 30)
            }
            self.minimumZoom = minimumZoom
            self.maximumZoom = maximumZoom
            self.zoomStops = stops
            self.zoomFactor = Double(device.videoZoomFactor)
            self.isFlashAvailable = flashAvailable
            self.isLivePhotoAvailable = liveAvailable
            self.livePhotoEnabled = liveEnabled && hasAudioInput
            self.isPortraitDepthAvailable = portraitAvailable
            self.minimumExposureBias = Double(device.minExposureTargetBias)
            self.maximumExposureBias = Double(device.maxExposureTargetBias)
            self.exposureBias = Double(device.exposureTargetBias)
            self.minimumISO = Double(device.activeFormat.minISO)
            self.maximumISO = Double(device.activeFormat.maxISO)
            self.iso = Double(device.iso)
            let durationRange = device.activeFormat
            self.minimumShutterSeconds = max(1.0 / 100_000.0, durationRange.minExposureDuration.seconds)
            self.maximumShutterSeconds = max(self.minimumShutterSeconds, durationRange.maxExposureDuration.seconds)
            self.shutterSeconds = min(max(device.exposureDuration.seconds, self.minimumShutterSeconds), self.maximumShutterSeconds)
            self.manualExposureEnabled = device.exposureMode == .custom
            self.manualFocusEnabled = device.focusMode == .locked
            self.focusPosition = Double(device.lensPosition)
            self.apertureLabel = String(format: "ƒ/%.2f", Double(device.lensAperture))
            if self.captureMode == .video {
                self.setVideoFrameRate(self.videoFrameRate)
            }
            if !self.availablePhotoFormats.contains(self.photoFormat) {
                self.photoFormat = self.availablePhotoFormats.first ?? .jpeg
            }
            if !self.availableMegapixels.contains(self.selectedMegapixels) {
                self.selectedMegapixels = self.availableMegapixels.last ?? 12
            }
            let preferredMegapixels = self.availableMegapixels.contains(self.preferences.selectedMegapixels)
                ? self.preferences.selectedMegapixels
                : self.selectedMegapixels
            self.setMegapixels(preferredMegapixels)
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self, let oldDevice = self.currentDevice else { return }
            let newPosition: AVCaptureDevice.Position = oldDevice.position == .back ? .front : .back
            guard let newDevice = Self.defaultCamera(position: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

            self.session.beginConfiguration()
            if let currentInput = self.currentInput {
                self.session.removeInput(currentInput)
            }
            guard self.session.canAddInput(newInput) else {
                if let oldInput = self.currentInput, self.session.canAddInput(oldInput) {
                    self.session.addInput(oldInput)
                }
                self.session.commitConfiguration()
                return
            }
            self.session.addInput(newInput)
            self.currentInput = newInput
            self.currentDevice = newDevice
            self.configurePhotoDimensions(for: newDevice)
            self.photoOutput.isLivePhotoCaptureEnabled = false
            self.session.commitConfiguration()

            self.preferences.livePhotoEnabled = false
            DispatchQueue.main.async {
                self.livePhotoEnabled = false
                self.persistPreferences()
                self.publishCapabilities(for: newDevice)
                self.statusMessage = newPosition == .front ? "Front camera" : "Rear camera"
            }
        }
    }

    func setCaptureMode(_ mode: NativeCaptureMode) {
        guard mode != .portrait || isPortraitDepthAvailable else {
            statusMessage = "Portrait depth capture is unavailable on this camera."
            return
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let preset: AVCaptureSession.Preset = mode == .video ? self.videoResolution.sessionPreset : .photo
            self.session.beginConfiguration()
            if self.session.canSetSessionPreset(preset) {
                self.session.sessionPreset = preset
            } else if mode == .video && self.session.canSetSessionPreset(.high) {
                self.session.sessionPreset = .high
            }
            // Live Photo is a photo-only capture operation. Disable the output
            // before entering Portrait or Video so an old toggle cannot leak into
            // an incompatible capture mode.
            if mode != .photo {
                self.photoOutput.isLivePhotoCaptureEnabled = false
            }
            self.session.commitConfiguration()
            if let device = self.currentDevice {
                self.publishCapabilities(for: device)
            }
            DispatchQueue.main.async {
                self.captureMode = mode
                if mode != .photo {
                    self.livePhotoEnabled = false
                    self.preferences.livePhotoEnabled = false
                }
                if mode == .portrait {
                    self.photoAspect = .fourThree
                    self.preferences.photoAspect = NativePhotoAspect.fourThree.rawValue
                    // Portrait requires a processed still so depth and matte
                    // attachments can remain embedded in the saved photo.
                    if self.photoFormat.requiresRAW {
                        self.photoFormat = self.availablePhotoFormats.contains(.heif) ? .heif : .jpeg
                        self.preferences.photoFormat = self.photoFormat.rawValue
                    }
                }
                self.persistPreferences()
                if mode == .video {
                    self.setVideoFrameRate(self.videoFrameRate)
                }
                self.statusMessage = mode == .portrait ? "Portrait mode" : mode == .video ? "Video mode" : "Photo mode"
            }
        }
    }

    func setVideoResolution(_ resolution: NativeVideoResolution) {
        guard captureMode == .video else {
            videoResolution = resolution
            preferences.videoResolution = resolution.rawValue
            persistPreferences()
            return
        }

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let preset = resolution.sessionPreset
            guard self.session.canSetSessionPreset(preset) else {
                DispatchQueue.main.async {
                    self.statusMessage = "\(resolution.rawValue) video is unavailable on this camera."
                }
                return
            }

            self.session.beginConfiguration()
            self.session.sessionPreset = preset
            self.session.commitConfiguration()
            self.publishCapabilities(for: device)

            DispatchQueue.main.async {
                self.videoResolution = resolution
                self.preferences.videoResolution = resolution.rawValue
                self.persistPreferences()
                // publishCapabilities updates the frame-rate list before this
                // main-queue block, so the selected rate is revalidated.
                self.setVideoFrameRate(self.videoFrameRate)
                self.statusMessage = "Video resolution: \(resolution.rawValue)"
            }
        }
    }

    func setVideoFrameRate(_ fps: Int) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  self.availableVideoFrameRates.contains(fps),
                  device.activeFormat.videoSupportedFrameRateRanges.contains(where: {
                      Double(fps) >= $0.minFrameRate - 0.25 &&
                      Double(fps) <= $0.maxFrameRate + 0.25
                  }) else {
                DispatchQueue.main.async {
                    self?.statusMessage = "That frame rate is not supported by the active camera format."
                }
                return
            }
            do {
                try device.lockForConfiguration()
                let duration = CMTime(value: 1, timescale: CMTimeScale(fps))
                device.activeVideoMinFrameDuration = duration
                device.activeVideoMaxFrameDuration = duration
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.videoFrameRate = fps
                    self.preferences.videoFrameRate = fps
                    self.persistPreferences()
                    self.statusMessage = "Video set to \(fps) FPS"
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setZoom(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let safe = NativeCameraPolicy.bounded(
                value,
                minimum: Double(device.minAvailableVideoZoomFactor),
                maximum: Double(device.maxAvailableVideoZoomFactor)
            )
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = CGFloat(safe)
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.zoomFactor = safe
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func focusAndExpose(at point: CGPoint) {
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
                DispatchQueue.main.async {
                    self.manualFocusEnabled = false
                    self.manualExposureEnabled = false
                    self.statusMessage = "Focus and exposure set"
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setFlashMode(_ mode: NativeFlashMode) {
        guard isFlashAvailable else {
            flashMode = .off
            statusMessage = "Flash is unavailable on the front camera."
            return
        }
        guard photoOutput.supportedFlashModes.contains(mode.avMode) else {
            statusMessage = "This flash mode is not supported by the active camera."
            return
        }
        flashMode = mode
        preferences.flashMode = mode.rawValue
        persistPreferences()
    }

    func setPhotoFormat(_ format: NativePhotoFormat) {
        guard availablePhotoFormats.contains(format) else {
            statusMessage = "\(format.rawValue) is not supported by the active camera."
            return
        }
        photoFormat = format
        preferences.photoFormat = format.rawValue
        if format.requiresRAW {
            livePhotoEnabled = false
            preferences.livePhotoEnabled = false
            sessionQueue.async { [weak self] in
                guard let self, self.photoOutput.isLivePhotoCaptureEnabled else { return }
                self.session.beginConfiguration()
                self.photoOutput.isLivePhotoCaptureEnabled = false
                self.session.commitConfiguration()
            }
        }
        persistPreferences()
    }

    func setMegapixels(_ value: Int) {
        guard availableMegapixels.contains(value) else { return }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let dimensions = device.activeFormat.supportedMaxPhotoDimensions
            guard let match = dimensions.min(by: {
                abs(NativeCameraPolicy.megapixels(width: Int($0.width), height: Int($0.height)) - value) <
                abs(NativeCameraPolicy.megapixels(width: Int($1.width), height: Int($1.height)) - value)
            }) else { return }
            self.session.beginConfiguration()
            self.photoOutput.maxPhotoDimensions = match
            self.session.commitConfiguration()
            self.selectedPhotoDimensions = match
            DispatchQueue.main.async {
                self.selectedMegapixels = NativeCameraPolicy.megapixels(
                    width: Int(match.width),
                    height: Int(match.height)
                )
                self.preferences.selectedMegapixels = self.selectedMegapixels
                self.persistPreferences()
            }
        }
    }

    func setAspect(_ aspect: NativePhotoAspect) {
        guard canSelectPhotoAspect else {
            statusMessage = "Aspect cropping is unavailable in Portrait, Video or Live Photo mode."
            return
        }
        photoAspect = aspect
        preferences.photoAspect = aspect.rawValue
        persistPreferences()
    }

    func setTimer(_ value: NativeTimer) {
        timer = value
        preferences.timerSeconds = value.rawValue
        persistPreferences()
    }

    func setLivePhotoEnabled(_ enabled: Bool) {
        guard !photoFormat.requiresRAW, captureMode == .photo else {
            livePhotoEnabled = false
            statusMessage = "Live Photo requires standard HEIF or JPEG Photo mode."
            return
        }
        guard photoOutput.isLivePhotoCaptureSupported else {
            livePhotoEnabled = false
            statusMessage = "Live Photo is not supported by this camera."
            return
        }
        if !enabled {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.session.beginConfiguration()
                self.photoOutput.isLivePhotoCaptureEnabled = false
                self.session.commitConfiguration()
                DispatchQueue.main.async {
                    self.livePhotoEnabled = false
                    self.preferences.livePhotoEnabled = false
                    self.persistPreferences()
                }
            }
            return
        }

        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            guard let self else { return }
            self.sessionQueue.async {
                guard granted else {
                    DispatchQueue.main.async {
                        self.livePhotoEnabled = false
                        self.isLivePhotoAvailable = false
                        self.statusMessage = "Microphone access is needed for Live Photo sound."
                    }
                    return
                }
                self.session.beginConfiguration()
                self.addAudioInputIfNeeded()
                let supported = self.photoOutput.isLivePhotoCaptureSupported
                if supported {
                    self.photoOutput.isLivePhotoCaptureEnabled = true
                    self.photoOutput.isLivePhotoAutoTrimmingEnabled = true
                }
                self.session.commitConfiguration()
                DispatchQueue.main.async {
                    self.isLivePhotoAvailable = supported
                    self.livePhotoEnabled = supported && self.audioInput != nil
                    if self.livePhotoEnabled {
                        self.burstMode = .off
                        self.preferences.burstCount = NativeBurstMode.off.rawValue
                        self.photoAspect = .fourThree
                        self.preferences.photoAspect = NativePhotoAspect.fourThree.rawValue
                    }
                    self.preferences.livePhotoEnabled = self.livePhotoEnabled
                    self.persistPreferences()
                    if !self.livePhotoEnabled {
                        self.statusMessage = "Live Photo could not be enabled for this camera."
                    }
                }
            }
        }
    }

    private func addAudioInputIfNeeded() {
        guard audioInput == nil,
              let microphone = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: microphone),
              session.canAddInput(input) else { return }
        session.addInput(input)
        audioInput = input
    }

    func setExposureBias(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let safe = NativeCameraPolicy.bounded(
                value,
                minimum: Double(device.minExposureTargetBias),
                maximum: Double(device.maxExposureTargetBias)
            )
            device.setExposureTargetBias(Float(safe), completionHandler: nil)
            DispatchQueue.main.async { self.exposureBias = safe }
        }
    }

    func setManualExposure(iso newISO: Double, shutter newShutter: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isExposureModeSupported(.custom) else { return }
            let safeISO = NativeCameraPolicy.bounded(
                newISO,
                minimum: Double(device.activeFormat.minISO),
                maximum: Double(device.activeFormat.maxISO)
            )
            let safeShutter = NativeCameraPolicy.bounded(
                newShutter,
                minimum: device.activeFormat.minExposureDuration.seconds,
                maximum: device.activeFormat.maxExposureDuration.seconds
            )
            do {
                try device.lockForConfiguration()
                device.setExposureModeCustom(
                    duration: CMTime(seconds: safeShutter, preferredTimescale: 1_000_000_000),
                    iso: Float(safeISO),
                    completionHandler: nil
                )
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.iso = safeISO
                    self.shutterSeconds = safeShutter
                    self.manualExposureEnabled = true
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setAutomaticExposure() {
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

    func setManualFocus(_ position: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isFocusModeSupported(.locked) else { return }
            let safe = NativeCameraPolicy.bounded(position, minimum: 0, maximum: 1)
            do {
                try device.lockForConfiguration()
                device.setFocusModeLocked(lensPosition: Float(safe), completionHandler: nil)
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.focusPosition = safe
                    self.manualFocusEnabled = true
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setAutomaticFocus() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.manualFocusEnabled = false }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setWhiteBalance(kelvin: Double, tint: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isWhiteBalanceModeSupported(.locked) else { return }
            do {
                try device.lockForConfiguration()
                let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                    temperature: Float(kelvin),
                    tint: Float(tint)
                )
                let gains = device.deviceWhiteBalanceGains(for: values)
                let maximum = device.maxWhiteBalanceGain
                let safeGains = AVCaptureDevice.WhiteBalanceGains(
                    redGain: min(maximum, max(1, gains.redGain)),
                    greenGain: min(maximum, max(1, gains.greenGain)),
                    blueGain: min(maximum, max(1, gains.blueGain))
                )
                device.setWhiteBalanceModeLocked(with: safeGains, completionHandler: nil)
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.whiteBalanceKelvin = kelvin
                    self.whiteBalanceTint = tint
                    self.manualWhiteBalanceEnabled = true
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setAutomaticWhiteBalance() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.manualWhiteBalanceEnabled = false }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setCaptureRotationAngle(_ angle: CGFloat) {
        guard angle.isFinite else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.requestedCaptureAngle = angle
            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            if let connection = self.movieOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    func setMirrorFrontPhotos(_ enabled: Bool) {
        mirrorFrontPhotos = enabled
        preferences.mirrorFrontPhotos = enabled
        persistPreferences()
        sessionQueue.async { [weak self] in
            guard let self, self.currentDevice?.position == .front,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isVideoMirroringSupported else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = enabled
        }
    }

    func capturePhoto() {
        guard captureMode != .video else {
            statusMessage = "Switch to Photo or Portrait to take a still image."
            return
        }
        guard !isCapturing, !burstSessionActive else {
            statusMessage = "The current capture sequence is still running."
            return
        }
        guard timer.rawValue > 0 else {
            beginStillCaptureSequence()
            return
        }
        countdownWorkItem?.cancel()
        beginCountdown(timer.rawValue)
    }

    private func beginStillCaptureSequence() {
        burstShotsRemaining = max(0, burstMode.rawValue - 1)
        burstSessionActive = burstShotsRemaining > 0
        performPhotoCapture()
    }

    private func finishBurstSequence() {
        burstShotsRemaining = 0
        burstSessionActive = false
    }

    private func beginCountdown(_ remaining: Int) {
        countdown = remaining
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if remaining > 1 {
                self.beginCountdown(remaining - 1)
            } else {
                self.countdown = nil
                self.beginStillCaptureSequence()
            }
        }
        countdownWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func cancelCountdown() {
        countdownWorkItem?.cancel()
        countdownWorkItem = nil
        countdown = nil
    }

    func setBurstMode(_ mode: NativeBurstMode) {
        guard captureMode != .video, !livePhotoEnabled else {
            statusMessage = "Burst capture is unavailable in Video and Live Photo modes."
            return
        }
        guard !isCapturing, !burstSessionActive, countdown == nil else {
            statusMessage = "Wait for the current capture sequence to finish."
            return
        }
        burstMode = mode
        preferences.burstCount = mode.rawValue
        persistPreferences()
    }

    private func performPhotoCapture() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.session.isRunning, !self.isCapturing else {
                DispatchQueue.main.async {
                    self.finishBurstSequence()
                    self.statusMessage = "Camera is not ready for capture."
                }
                return
            }
            guard let settings = self.makePhotoSettings() else {
                DispatchQueue.main.async {
                    self.finishBurstSequence()
                    self.statusMessage = "The selected format is unavailable."
                }
                return
            }

            let delegate = NativePhotoCaptureDelegate { [weak self] result in
                guard let self else { return }
                self.photoDelegates[settings.uniqueID] = nil
                self.finishPhotoCapture(result)
            }
            self.photoDelegates[settings.uniqueID] = delegate
            DispatchQueue.main.async {
                self.isCapturing = true
                self.statusMessage = "Capturing…"
            }
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    private func makePhotoSettings() -> AVCapturePhotoSettings? {
        guard availablePhotoFormats.contains(photoFormat) else { return nil }
        let codec: AVVideoCodecType = photoFormat == .jpeg ? .jpeg : .hevc
        let processedFormat: [String: Any] = [AVVideoCodecKey: codec]
        let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
        let bayer = rawTypes.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
        let proRAW = rawTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })

        let settings: AVCapturePhotoSettings
        switch photoFormat {
        case .heif, .jpeg:
            settings = AVCapturePhotoSettings(format: processedFormat)
        case .bayerRAW:
            guard let bayer else { return nil }
            settings = AVCapturePhotoSettings(rawPixelFormatType: bayer)
        case .appleProRAW:
            guard photoOutput.isAppleProRAWEnabled, let proRAW else { return nil }
            settings = AVCapturePhotoSettings(rawPixelFormatType: proRAW)
        case .rawPlusHEIF:
            guard let bayer else { return nil }
            settings = AVCapturePhotoSettings(rawPixelFormatType: bayer, processedFormat: [AVVideoCodecKey: AVVideoCodecType.hevc])
        }

        settings.photoQualityPrioritization = .quality
        if let selectedPhotoDimensions,
           currentDevice?.activeFormat.supportedMaxPhotoDimensions.contains(where: {
               $0.width == selectedPhotoDimensions.width && $0.height == selectedPhotoDimensions.height
           }) == true {
            settings.maxPhotoDimensions = selectedPhotoDimensions
        }

        if let device = currentDevice, device.hasFlash,
           photoOutput.supportedFlashModes.contains(flashMode.avMode) {
            settings.flashMode = flashMode.avMode
        }

        if captureMode == .portrait && !photoFormat.requiresRAW {
            if photoOutput.isDepthDataDeliveryEnabled {
                settings.isDepthDataDeliveryEnabled = true
                settings.embedsDepthDataInPhoto = true
            }
            if photoOutput.isPortraitEffectsMatteDeliveryEnabled {
                settings.isPortraitEffectsMatteDeliveryEnabled = true
                settings.embedsPortraitEffectsMatteInPhoto = true
            }
        }

        if livePhotoEnabled && photoOutput.isLivePhotoCaptureEnabled && !photoFormat.requiresRAW {
            settings.livePhotoMovieFileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("GemLive-\(UUID().uuidString).mov")
        }
        return settings
    }

    private func finishPhotoCapture(_ result: NativePhotoCaptureResult) {
        if let error = result.error {
            if let url = result.livePhotoMovieURL { try? FileManager.default.removeItem(at: url) }
            DispatchQueue.main.async {
                self.isCapturing = false
                self.finishBurstSequence()
                self.statusMessage = error.localizedDescription
            }
            return
        }

        let primaryData = result.processedData ?? result.rawData
        guard let primaryData, !primaryData.isEmpty else {
            if let url = result.livePhotoMovieURL { try? FileManager.default.removeItem(at: url) }
            DispatchQueue.main.async {
                self.isCapturing = false
                self.finishBurstSequence()
                self.statusMessage = "The camera returned no image data."
            }
            return
        }

        let outputData: Data
        // Keep the original processed portrait resource intact: re-encoding it as
        // a flat image can discard its embedded depth and Portrait Effects Matte.
        // A Live Photo's paired-video metadata is also preserved by leaving its
        // source still resource untouched.
        if captureMode == .portrait || result.livePhotoMovieURL != nil {
            outputData = result.processedData ?? primaryData
        } else if let processed = result.processedData,
                  let cropped = NativePhotoProcessor.crop(
                    data: processed,
                    aspect: photoAspect,
                    preferHEIF: photoFormat != .jpeg
                  ) {
            outputData = cropped
        } else {
            outputData = primaryData
        }
        var editedOutputData = outputData
        var preservedOriginalData: Data?
        let canApplyStillEffects = captureMode == .photo &&
            result.livePhotoMovieURL == nil &&
            result.processedData != nil &&
            !photoFormat.rawOnly
        if canApplyStillEffects, photoEffects.isActive,
           let edited = NativePhotoProcessor.applyingEffects(
                data: outputData,
                effects: photoEffects,
                preferHEIF: photoFormat != .jpeg
           ) {
            preservedOriginalData = outputData
            editedOutputData = edited
        }

        saveCapture(
            processedData: result.processedData == nil ? nil : editedOutputData,
            originalProcessedData: preservedOriginalData,
            rawData: result.rawData,
            livePhotoMovieURL: result.livePhotoMovieURL
        )
    }

    private func saveCapture(
        processedData: Data?,
        originalProcessedData: Data?,
        rawData: Data?,
        livePhotoMovieURL: URL?
    ) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] authorization in
            guard let self else { return }
            guard authorization == .authorized || authorization == .limited else {
                if let livePhotoMovieURL { try? FileManager.default.removeItem(at: livePhotoMovieURL) }
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.finishBurstSequence()
                    self.statusMessage = "Allow Photos access to save your capture."
                }
                return
            }

            PHPhotoLibrary.shared().performChanges {
                let fileExtension = self.photoFormat == .jpeg ? "jpg" : "heic"

                if let originalProcessedData {
                    let originalRequest = PHAssetCreationRequest.forAsset()
                    let originalOptions = PHAssetResourceCreationOptions()
                    originalOptions.originalFilename = "GemPhotography-Original-\(UUID().uuidString).\(fileExtension)"
                    originalRequest.addResource(with: .photo, data: originalProcessedData, options: originalOptions)
                }

                if let processedData {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = "GemPhotography-\(UUID().uuidString).\(fileExtension)"
                    request.addResource(with: .photo, data: processedData, options: options)
                    if let livePhotoMovieURL,
                       FileManager.default.fileExists(atPath: livePhotoMovieURL.path) {
                        let videoOptions = PHAssetResourceCreationOptions()
                        videoOptions.originalFilename = livePhotoMovieURL.lastPathComponent
                        request.addResource(with: .pairedVideo, fileURL: livePhotoMovieURL, options: videoOptions)
                    }
                }

                if let rawData {
                    let rawRequest = PHAssetCreationRequest.forAsset()
                    let rawOptions = PHAssetResourceCreationOptions()
                    rawOptions.originalFilename = "GemPhotography-RAW-\(UUID().uuidString).dng"
                    rawRequest.addResource(with: .photo, data: rawData, options: rawOptions)
                }
            } completionHandler: { [weak self] success, error in
                if let livePhotoMovieURL { try? FileManager.default.removeItem(at: livePhotoMovieURL) }
                guard let self else { return }
                let imageData = processedData ?? rawData
                DispatchQueue.main.async {
                    self.isCapturing = false
                    if let imageData {
                        self.latestPhoto = UIImage(data: imageData)
                    }

                    if success && self.burstShotsRemaining > 0 {
                        self.burstShotsRemaining -= 1
                        let remaining = self.burstShotsRemaining
                        self.statusMessage = "Burst capture · \(remaining) remaining"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                            self.performPhotoCapture()
                        }
                    } else {
                        self.finishBurstSequence()
                        self.statusMessage = error?.localizedDescription ??
                            (success
                                ? (originalProcessedData == nil ? "Saved to Photos" : "Original and processed copy saved")
                                : "Capture could not be saved")
                    }
                }
            }
        }
    }

    func toggleVideoRecording() {
        guard captureMode == .video else {
            statusMessage = "Select Video mode first."
            return
        }
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            if self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
                return
            }

            AVCaptureDevice.requestAccess(for: .audio) { granted in
                self.sessionQueue.async {
                    guard self.session.isRunning, !self.movieOutput.isRecording else { return }
                    if granted && self.audioInput == nil {
                        self.session.beginConfiguration()
                        self.addAudioInputIfNeeded()
                        self.session.commitConfiguration()
                    }

                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("GemVideo-\(UUID().uuidString).mov")
                    if let connection = self.movieOutput.connection(with: .video),
                       connection.isVideoStabilizationSupported {
                        connection.preferredVideoStabilizationMode = .standard
                    }
                    self.movieOutput.startRecording(to: url, recordingDelegate: self)
                    let hasAudio = granted && self.audioInput != nil
                    DispatchQueue.main.async {
                        self.isRecording = true
                        self.statusMessage = hasAudio ? "Recording with audio" : "Recording without microphone audio"
                    }
                }
            }
        }
    }

    func stopVideoRecording() {
        sessionQueue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    private func saveVideo(at url: URL, error: Error?) {
        guard error == nil else {
            try? FileManager.default.removeItem(at: url)
            DispatchQueue.main.async {
                self.isRecording = false
                self.statusMessage = error?.localizedDescription ?? "Video recording failed"
            }
            return
        }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] authorization in
            guard let self else { return }
            guard authorization == .authorized || authorization == .limited else {
                try? FileManager.default.removeItem(at: url)
                DispatchQueue.main.async {
                    self.isRecording = false
                    self.statusMessage = "Allow Photos access to save the video."
                }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, saveError in
                try? FileManager.default.removeItem(at: url)
                DispatchQueue.main.async {
                    self.isRecording = false
                    self.statusMessage = saveError?.localizedDescription ??
                        (success ? "Video saved to Photos" : "Video could not be saved")
                }
            }
        }
    }

    private func restorePreferences() {
        guard let data = UserDefaults.standard.data(forKey: "GemPhotographyNative.preferences"),
              let saved = try? JSONDecoder().decode(NativeCameraPreferences.self, from: data) else {
            return
        }
        preferences = saved
        flashMode = NativeFlashMode(rawValue: saved.flashMode) ?? .off
        photoFormat = NativePhotoFormat(rawValue: saved.photoFormat) ?? .heif
        photoAspect = NativePhotoAspect(rawValue: saved.photoAspect) ?? .fourThree
        timer = NativeTimer(rawValue: saved.timerSeconds) ?? .off
        livePhotoEnabled = saved.livePhotoEnabled
        gridEnabled = saved.gridEnabled
        levelEnabled = saved.levelEnabled
        histogramEnabled = saved.histogramEnabled
        mirrorFrontPhotos = saved.mirrorFrontPhotos
        captureMode = NativeCaptureMode(rawValue: saved.selectedMode) ?? .photo
        selectedMegapixels = saved.selectedMegapixels
        videoFrameRate = saved.videoFrameRate ?? 30
        videoResolution = NativeVideoResolution(rawValue: saved.videoResolution ?? "") ?? .fourK
        burstMode = NativeBurstMode(rawValue: saved.burstCount ?? 1) ?? .off
        photoEffects = saved.photoEffects ?? NativePhotoEffects()
    }

    func persistPreferences() {
        preferences.flashMode = flashMode.rawValue
        preferences.photoFormat = photoFormat.rawValue
        preferences.photoAspect = photoAspect.rawValue
        preferences.timerSeconds = timer.rawValue
        preferences.livePhotoEnabled = livePhotoEnabled
        preferences.gridEnabled = gridEnabled
        preferences.levelEnabled = levelEnabled
        preferences.histogramEnabled = histogramEnabled
        preferences.mirrorFrontPhotos = mirrorFrontPhotos
        preferences.selectedMode = captureMode.rawValue
        preferences.selectedMegapixels = selectedMegapixels
        preferences.videoFrameRate = videoFrameRate
        preferences.videoResolution = videoResolution.rawValue
        preferences.burstCount = burstMode.rawValue
        preferences.photoEffects = photoEffects
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        UserDefaults.standard.set(data, forKey: "GemPhotographyNative.preferences")
    }

    func resetPreferences() {
        preferences = NativeCameraPreferences()
        flashMode = .off
        photoFormat = .heif
        photoAspect = .fourThree
        timer = .off
        livePhotoEnabled = false
        gridEnabled = false
        levelEnabled = true
        histogramEnabled = false
        mirrorFrontPhotos = false
        captureMode = .photo
        videoFrameRate = 30
        videoResolution = .fourK
        burstMode = .off
        photoEffects = NativePhotoEffects()
        persistPreferences()
        setCaptureMode(.photo)
        if let maximum = availableMegapixels.last {
            setMegapixels(maximum)
        }
        statusMessage = "Camera settings reset."
    }
}

extension CameraCaptureService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard histogramEnabled,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let planar = CVPixelBufferIsPlanar(pixelBuffer)
        let base = planar
            ? CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
            : CVPixelBufferGetBaseAddress(pixelBuffer)
        guard let base else { return }
        let width = planar ? CVPixelBufferGetWidthOfPlane(pixelBuffer, 0) : CVPixelBufferGetWidth(pixelBuffer)
        let height = planar ? CVPixelBufferGetHeightOfPlane(pixelBuffer, 0) : CVPixelBufferGetHeight(pixelBuffer)
        let rowBytes = planar ? CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0) : CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let stepX = max(1, width / 160)
        let stepY = max(1, height / 90)
        let range = CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        var bins = [Double](repeating: 0, count: 32)

        for y in stride(from: 0, to: height, by: stepY) {
            let row = bytes.advanced(by: y * rowBytes)
            for x in stride(from: 0, to: width, by: stepX) {
                let raw = Double(row[x])
                let value = range ? min(255, max(0, (raw - 16) * 255 / 219)) : raw
                bins[min(31, max(0, Int(value / 256 * 32)))] += 1
            }
        }
        let normalized = NativeCameraPolicy.normalizedHistogram(bins)
        DispatchQueue.main.async {
            self.histogram = normalized
        }
    }
}

extension CameraCaptureService: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didStartRecordingTo fileURL: URL,
        from connections: [AVCaptureConnection]
    ) {}

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        saveVideo(at: outputFileURL, error: error)
    }
}

private enum NativeCameraError: LocalizedError {
    case noCamera
    case cannotAddCamera
    case cannotAddPhotoOutput

    var errorDescription: String? {
        switch self {
        case .noCamera: return "No compatible iPhone camera was found."
        case .cannotAddCamera: return "The camera input could not be configured."
        case .cannotAddPhotoOutput: return "The photo output could not be configured."
        }
    }
}

private struct NativePhotoCaptureResult {
    let processedData: Data?
    let rawData: Data?
    let livePhotoMovieURL: URL?
    let error: Error?
}

private final class NativePhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private var processedData: Data?
    private var rawData: Data?
    private var livePhotoMovieURL: URL?
    private var captureError: Error?
    private let completion: (NativePhotoCaptureResult) -> Void

    init(completion: @escaping (NativePhotoCaptureResult) -> Void) {
        self.completion = completion
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error {
            captureError = error
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            captureError = NativeCameraError.cannotAddPhotoOutput
            return
        }
        if photo.isRawPhoto {
            rawData = data
        } else {
            processedData = data
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingLivePhotoToMovieFileAt outputFileURL: URL,
        duration: CMTime,
        photoDisplayTime: CMTime,
        resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error {
            captureError = error
        } else {
            livePhotoMovieURL = outputFileURL
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        completion(NativePhotoCaptureResult(
            processedData: processedData,
            rawData: rawData,
            livePhotoMovieURL: livePhotoMovieURL,
            error: error ?? captureError
        ))
    }
}
