import AVFoundation
import Combine
import CoreImage
import CoreVideo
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
    case unsupportedCaptureMode(String)
    case captureFailed
    case photosPermissionDenied

    var errorDescription: String? {
        switch self {
        case .noCamera: return "No compatible camera was found."
        case .cannotCreateInput: return "The selected camera could not be opened."
        case .cannotAddInput: return "The camera input could not be added."
        case .cannotAddOutput: return "The photo output could not be added."
        case .unsupportedCaptureMode(let name): return "\(name) is not supported by the active camera."
        case .captureFailed: return "The photograph could not be captured."
        case .photosPermissionDenied: return "Allow Gem Photography to add photographs to your Photos library."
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
    @Published var isFlashAvailable = false
    @Published var maxBracketedCapturePhotoCount = 0
    @Published var zoomFactor: CGFloat = 1
    @Published var availableLenses: [CameraLens] = []
    @Published var selectedLensID: String?
    @Published var availableCaptureModes: [CaptureMode] = [.heif, .jpeg]
    @Published var captureMode: CaptureMode = .heif
    @Published var availableResolutions: [PhotoResolution] = []
    @Published var selectedResolutionID: String?
    @Published var latestPhoto: UIImage?
    @Published var latestOriginalData: Data?
    @Published var latestRawData: Data?
    @Published var showEditor = false
    @Published var manualISO: Double = 100
    @Published var manualShutter: Double = 1.0 / 120.0
    @Published var isoRange: ClosedRange<Double> = 25...1600
    @Published var shutterRange: ClosedRange<Double> = (1.0 / 8000.0)...(1.0 / 2.0)
    @Published var manualExposureEnabled = false
    @Published var exposureBias: Double = 0
    @Published var exposureBiasRange: ClosedRange<Double> = -2...2
    @Published var exposureLocked = false
    @Published var whiteBalanceKelvin: Double = 5600
    @Published var whiteBalanceTint: Double = 0
    @Published var manualWhiteBalanceEnabled = false
    @Published var focusPosition: Double = 0.5
    @Published var manualFocusEnabled = false
    @Published var histogram: [Double] = Array(repeating: 0, count: 32)
    @Published var highlightPercent: Double = 0
    @Published var histogramEnabled = true
    @Published var adjustments = PhotoAdjustments()
    @Published var beauty = BeautySettings()
    @Published var savedPresets: [PhotoPreset] = PhotoPresetStorage.load()
    @Published var availableFlashModes: [String] = ["Off"]

    private let sessionQueue = DispatchQueue(label: "com.gemphotography.camera.session", qos: .userInitiated)
    private let analysisQueue = DispatchQueue(label: "com.gemphotography.camera.analysis", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var currentInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var rearDevices: [AVCaptureDevice] = []
    private var photoDelegate: PhotoCaptureDelegate?
    private var bracketDelegate: ExposureBracketDelegate?
    private var didConfigureSession = false
    private var analysisFrameCount = 0
    private var selectedDimensions: CMVideoDimensions?
    private var latestProcessedData: Data?
    private var burstCaptureActive = false
    private var burstShotsRemaining = 0
    private var latestOutputIsHEIF = true

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted { self.configureAndStart() }
                else { DispatchQueue.main.async { self.statusMessage = "Camera access is required." } }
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
            DispatchQueue.main.async { self.isCameraReady = false }
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                if !self.didConfigureSession { try self.configureSession() }
                if !self.session.isRunning { self.session.startRunning() }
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
        guard let device = Self.defaultBackCamera() else { throw CameraManagerError.noCamera }
        let input: AVCaptureDeviceInput
        do { input = try AVCaptureDeviceInput(device: device) }
        catch { throw CameraManagerError.cannotCreateInput }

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
        // Enable ProRAW before startRunning; Apple documents that changing it later
        // requires an expensive capture-pipeline reconfiguration.
        photoOutput.isAppleProRAWEnabled = photoOutput.isAppleProRAWSupported
        if photoOutput.isDepthDataDeliverySupported {
            photoOutput.isDepthDataDeliveryEnabled = true
        }
        if photoOutput.isPortraitEffectsMatteDeliverySupported {
            photoOutput.isPortraitEffectsMatteDeliveryEnabled = true
        }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            videoOutput.setSampleBufferDelegate(self, queue: analysisQueue)
        }

        currentInput = input
        currentDevice = device
        rearDevices = Self.discoverRearCameras()
        selectedDimensions = Self.largestPhotoDimensions(for: device)
        if let selectedDimensions {
            photoOutput.maxPhotoDimensions = selectedDimensions
        }
        session.commitConfiguration()
        didConfigureSession = true
        publishCapabilities(for: device)
    }

    private static func defaultBackCamera() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private static func discoverRearCameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
            mediaType: .video,
            position: .back
        ).devices
    }

    private static func largestPhotoDimensions(for device: AVCaptureDevice) -> CMVideoDimensions? {
        device.activeFormat.supportedMaxPhotoDimensions.max {
            Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height)
        }
    }

    private func publishCapabilities(for device: AVCaptureDevice) {
        let lensChoices = rearDevices.map {
            CameraLens(id: $0.uniqueID, title: Self.lensTitle(for: $0))
        }.sorted { Self.sortValue(for: $0.title) < Self.sortValue(for: $1.title) }

        let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
        let hasBayer = rawTypes.contains { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
        let hasProRAW = photoOutput.isAppleProRAWEnabled &&
            rawTypes.contains { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
        let codecs = photoOutput.availablePhotoCodecTypes
        let supportedNames = Set(CapturePolicy.availableModeNames(
            supportsHEIF: codecs.contains(.hevc),
            supportsJPEG: codecs.contains(.jpeg),
            supportsBayerRAW: hasBayer,
            supportsProRAW: hasProRAW
        ))
        let modes = CaptureMode.allCases.filter { supportedNames.contains($0.rawValue) }

        let dimensionOptions = CapturePolicy.sortedResolutions(
            device.activeFormat.supportedMaxPhotoDimensions.map {
                PhotoSizeOption(width: Int($0.width), height: Int($0.height))
            }
        )
        let dimensions = dimensionOptions.map {
            PhotoResolution(width: Int32($0.width), height: Int32($0.height))
        }
        let minISO = Double(device.activeFormat.minISO)
        let maxISO = Double(device.activeFormat.maxISO)
        let minShutter = device.activeFormat.minExposureDuration.seconds
        let maxShutter = device.activeFormat.maxExposureDuration.seconds
        let minBias = Double(device.minExposureTargetBias)
        let maxBias = Double(device.maxExposureTargetBias)
        let currentBias = Double(device.exposureTargetBias)
        let bracketCount = photoOutput.maxBracketedCapturePhotoCount

        DispatchQueue.main.async {
            self.isFrontCamera = device.position == .front
            self.selectedLensID = device.uniqueID
            self.availableLenses = device.position == .back ? lensChoices : []
            self.isFlashAvailable = device.hasFlash
            self.maxBracketedCapturePhotoCount = bracketCount
            self.zoomFactor = device.videoZoomFactor
            self.isoRange = minISO...maxISO
            self.shutterRange = min(minShutter, maxShutter)...max(minShutter, maxShutter)
            self.manualISO = CapturePolicy.clamp(Double(device.iso), lower: minISO, upper: maxISO)
            self.manualShutter = CapturePolicy.clamp(
                device.exposureDuration.seconds,
                lower: self.shutterRange.lowerBound,
                upper: self.shutterRange.upperBound
            )
            self.manualExposureEnabled = device.exposureMode == .custom
            self.exposureBiasRange = minBias...maxBias
            self.exposureBias = CapturePolicy.clamp(currentBias, lower: minBias, upper: maxBias)
            self.exposureLocked = device.exposureMode == .locked
            self.focusPosition = Double(device.lensPosition)
            self.manualFocusEnabled = device.focusMode == .locked
            self.availableCaptureModes = modes
            if !modes.contains(self.captureMode) {
                self.captureMode = modes.first ?? .jpeg
            }
            self.availableResolutions = dimensions
            self.selectedResolutionID = dimensions.last?.id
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
        switch title {
        case "0.5×": return 0
        case "1×": return 1
        default: return 2
        }
    }

    func selectLens(id: String) {
        sessionQueue.async { [weak self] in
            guard let self, self.currentDevice?.position == .back,
                  let device = self.rearDevices.first(where: { $0.uniqueID == id }) else { return }
            self.replaceCameraInput(with: device)
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let target: AVCaptureDevice.Position = self.currentDevice?.position == .front ? .back : .front
            let device = target == .front
                ? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                : Self.defaultBackCamera()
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
            if let currentInput { session.removeInput(currentInput) }
            guard session.canAddInput(newInput) else {
                if let currentInput, session.canAddInput(currentInput) { session.addInput(currentInput) }
                session.commitConfiguration()
                throw CameraManagerError.cannotAddInput
            }
            session.addInput(newInput)
            currentInput = newInput
            currentDevice = device
            selectedDimensions = Self.largestPhotoDimensions(for: device)
            if let selectedDimensions { photoOutput.maxPhotoDimensions = selectedDimensions }
            session.commitConfiguration()
            rearDevices = Self.discoverRearCameras()
            publishCapabilities(for: device)
            DispatchQueue.main.async {
                self.statusMessage = "Ready"
                self.flashEnabled = false
            }
        } catch {
            DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
        }
    }

    func setResolution(id: String) {
        guard let value = availableResolutions.first(where: { $0.id == id }) else { return }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.activeFormat.supportedMaxPhotoDimensions.contains(where: {
                      $0.width == value.width && $0.height == value.height
                  }) else { return }
            self.selectedDimensions = value.dimensions
            self.photoOutput.maxPhotoDimensions = value.dimensions
            DispatchQueue.main.async { self.selectedResolutionID = value.id }
        }
    }

    func setCaptureMode(_ mode: CaptureMode) {
        guard availableCaptureModes.contains(mode) else {
            statusMessage = CameraManagerError.unsupportedCaptureMode(mode.rawValue).localizedDescription
            return
        }
        captureMode = mode
    }

    func setZoom(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let minimum = device.minAvailableVideoZoomFactor
            let maximum = min(device.maxAvailableVideoZoomFactor, 15)
            let safe = min(max(factor, minimum), maximum)
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = safe
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.zoomFactor = safe }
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
                    if device.isFocusModeSupported(.autoFocus) { device.focusMode = .autoFocus }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.manualFocusEnabled = false }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func toggleFlash() {
        guard isFlashAvailable else {
            statusMessage = "Flash is not available on the selected camera."
            return
        }
        flashEnabled.toggle()
    }

    func setExposureBias(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.exposureMode != .custom,
                  !self.exposureLocked else { return }
            let safe = CapturePolicy.clamp(
                value,
                lower: Double(device.minExposureTargetBias),
                upper: Double(device.maxExposureTargetBias)
            )
            device.setExposureTargetBias(Float(safe), completionHandler: nil)
            DispatchQueue.main.async { self.exposureBias = safe }
        }
    }

    func setExposureLock(_ locked: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isExposureModeSupported(locked ? .locked : .continuousAutoExposure) else { return }
            do {
                try device.lockForConfiguration()
                device.exposureMode = locked ? .locked : .continuousAutoExposure
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.exposureLocked = locked
                    if locked { self.statusMessage = "Auto exposure locked" }
                    else { self.statusMessage = "Auto exposure active" }
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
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
            let safeDuration = min(max(shutter, device.activeFormat.minExposureDuration.seconds),
                                   device.activeFormat.maxExposureDuration.seconds)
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
                DispatchQueue.main.async {
                    self.manualExposureEnabled = false
                    self.exposureLocked = false
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func setWhiteBalance(kelvin: Double, tint: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isWhiteBalanceModeSupported(.locked) else { return }
            let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                temperature: Float(kelvin), tint: Float(tint)
            )
            var gains = device.deviceWhiteBalanceGains(for: values)
            let maximum = device.maxWhiteBalanceGain
            gains.redGain = min(max(1, gains.redGain), maximum)
            gains.greenGain = min(max(1, gains.greenGain), maximum)
            gains.blueGain = min(max(1, gains.blueGain), maximum)
            do {
                try device.lockForConfiguration()
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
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

    func useAutomaticWhiteBalance() {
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

    func setManualFocus(_ position: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice,
                  device.isFocusModeSupported(.locked) else { return }
            do {
                try device.lockForConfiguration()
                device.setFocusModeLocked(lensPosition: Float(min(1, max(0, position))), completionHandler: nil)
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.focusPosition = position
                    self.manualFocusEnabled = true
                }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func useAutomaticFocus() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.manualFocusEnabled = false }
            } catch {
                DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
            }
        }
    }

    func importCubeLUT(data: Data, name: String) {
        guard let cube = PhotoProcessor.parseCubeLUT(data) else {
            statusMessage = "This .cube file is invalid or uses an unsupported 1D/non-standard domain."
            return
        }
        adjustments.customLUTData = cube.data
        adjustments.customLUTDimension = cube.dimension
        adjustments.customLUTName = name
        statusMessage = "Imported LUT: \(name)"
    }

    func removeCubeLUT() {
        adjustments.customLUTData = nil
        adjustments.customLUTDimension = nil
        adjustments.customLUTName = nil
        statusMessage = "Custom LUT removed."
    }

    func savePreset(named name: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            statusMessage = "Enter a name for this preset."
            return
        }
        let preset = PhotoPreset(
            name: cleanName,
            adjustments: adjustments,
            beauty: beauty
        )
        savedPresets.removeAll { $0.name.localizedCaseInsensitiveCompare(cleanName) == .orderedSame }
        savedPresets.insert(preset, at: 0)
        PhotoPresetStorage.save(savedPresets)
        statusMessage = "Saved preset: \(cleanName)"
    }

    func applyPreset(_ preset: PhotoPreset) {
        adjustments = preset.adjustments
        beauty = preset.beauty
        statusMessage = "Applied preset: \(preset.name)"
    }

    func deletePreset(_ preset: PhotoPreset) {
        savedPresets.removeAll { $0.id == preset.id }
        PhotoPresetStorage.save(savedPresets)
        statusMessage = "Deleted preset: \(preset.name)"
    }

    func updateAdjustments(_ update: (inout PhotoAdjustments) -> Void) {
        update(&adjustments)
    }

    func updateBeauty(_ update: (inout BeautySettings) -> Void) {
        update(&beauty)
    }

    func captureExposureBracket() {
        guard isCameraReady, !isCapturing else { return }
        isCapturing = true
        statusMessage = "Preparing 3-shot exposure bracket…"

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            guard self.photoOutput.maxBracketedCapturePhotoCount >= 3 else {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.statusMessage = "This camera does not support a 3-shot exposure bracket."
                }
                return
            }
            guard device.exposureMode == .continuousAutoExposure else {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.statusMessage = "Switch to automatic exposure before using exposure bracketing."
                }
                return
            }

            let minimumBias = Double(device.minExposureTargetBias)
            let maximumBias = Double(device.maxExposureTargetBias)
            let requestedBiases = [-2.0, 0.0, 2.0].map {
                CapturePolicy.clamp($0, lower: minimumBias, upper: maximumBias)
            }
            guard Set(requestedBiases).count == 3 else {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.statusMessage = "This camera's exposure range is too narrow for a -2 / 0 / +2 EV bracket."
                }
                return
            }

            let makeSettings = AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(exposureTargetBias:)
            let bracketedSettings = requestedBiases.map { makeSettings(Float($0)) }
            let codec: AVVideoCodecType = self.photoOutput.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
            let settings = AVCapturePhotoBracketSettings(
                rawPixelFormatType: 0,
                processedFormat: [AVVideoCodecKey: codec],
                bracketedSettings: bracketedSettings
            )
            settings.isLensStabilizationEnabled = self.photoOutput.isLensStabilizationDuringBracketedCaptureSupported
            settings.photoQualityPrioritization = .quality
            if let dimensions = self.selectedDimensions {
                settings.maxPhotoDimensions = dimensions
            }
            if device.hasFlash {
                settings.flashMode = self.flashEnabled ? .on : .off
            }

            let fileExtension = codec == .hevc ? "heic" : "jpg"
            let delegate = ExposureBracketDelegate { [weak self] frames, error in
                guard let self else { return }
                self.finishExposureBracket(frames, fileExtension: fileExtension, error: error)
            }
            self.bracketDelegate = delegate
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
            DispatchQueue.main.async {
                self.statusMessage = "Capturing -2 / 0 / +2 EV bracket…"
            }
        }
    }

    private func finishExposureBracket(_ frames: [Data], fileExtension: String, error: Error?) {
        if let error {
            DispatchQueue.main.async {
                self.isCapturing = false
                self.statusMessage = "Bracket capture failed: \(error.localizedDescription)"
                self.bracketDelegate = nil
            }
            return
        }
        guard frames.count == 3 else {
            DispatchQueue.main.async {
                self.isCapturing = false
                self.statusMessage = "Bracket incomplete: received \(frames.count) of 3 frames."
                self.bracketDelegate = nil
            }
            return
        }

        let assets = frames.enumerated().map { index, data in
            (data, "GemPhoto-Bracket-\(index + 1)-\(UUID().uuidString).\(fileExtension)")
        }
        savePhotoAssets(assets) { [weak self] success, message in
            guard let self else { return }
            DispatchQueue.main.async {
                self.isCapturing = false
                let middle = frames[1]
                self.latestOriginalData = middle
                self.latestProcessedData = middle
                self.latestPhoto = UIImage(data: middle)
                self.statusMessage = success
                    ? "Saved all 3 exposure bracket frames."
                    : "Bracket captured, but saving failed: \(message)"
                self.bracketDelegate = nil
            }
        }
    }

    func captureBurst(count: Int = 5) {
        guard isCameraReady, !isCapturing else { return }
        let safeCount = min(max(count, 2), 5)
        burstCaptureActive = true
        burstShotsRemaining = safeCount - 1
        statusMessage = "Starting \(safeCount)-shot burst…"
        capturePhoto()
    }

    func capturePhoto(after delay: TimeInterval = 0) {
        guard isCameraReady, !isCapturing else { return }
        if delay > 0 {
            statusMessage = "Photo timer: \(Int(delay))"
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.capturePhoto(after: 0)
            }
            return
        }
        isCapturing = true
        statusMessage = "Capturing…"

        let modeSnapshot = captureMode
        let adjustmentSnapshot = adjustments
        let beautySnapshot = beauty
        let flashSnapshot = flashEnabled
        let resolutionSnapshot = selectedDimensions

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                let settings = try self.makePhotoSettings(
                    mode: modeSnapshot, device: device, flash: flashSnapshot, dimensions: resolutionSnapshot
                )
                let delegate = PhotoCaptureDelegate { [weak self] bundle in
                    guard let self else { return }
                    DispatchQueue.global(qos: .userInitiated).async {
                        self.finishCapture(
                            bundle, mode: modeSnapshot,
                            adjustments: adjustmentSnapshot, beauty: beautySnapshot
                        )
                    }
                }
                self.photoDelegate = delegate
                self.photoOutput.capturePhoto(with: settings, delegate: delegate)
            } catch {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func makePhotoSettings(
        mode: CaptureMode,
        device: AVCaptureDevice,
        flash: Bool,
        dimensions: CMVideoDimensions?
    ) throws -> AVCapturePhotoSettings {
        let codec: AVVideoCodecType = mode.usesHEIF ? .hevc : .jpeg
        let canProcess = mode == .heif || mode == .jpeg || mode == .rawPlusHEIF
        if canProcess && !photoOutput.availablePhotoCodecTypes.contains(codec) {
            throw CameraManagerError.unsupportedCaptureMode(mode.rawValue)
        }

        var settings: AVCapturePhotoSettings
        if mode.requiresRAW {
            let rawFormats = photoOutput.availableRawPhotoPixelFormatTypes
            let rawType: OSType?
            switch mode {
            case .appleProRAW:
                rawType = rawFormats.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            case .bayerRAW:
                rawType = rawFormats.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
            case .rawPlusHEIF:
                rawType = rawFormats.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
                    ?? rawFormats.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            default:
                rawType = nil
            }
            guard let rawType else {
                throw CameraManagerError.unsupportedCaptureMode(mode.rawValue)
            }
            if mode.rawOnly {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            } else {
                settings = AVCapturePhotoSettings(
                    rawPixelFormatType: rawType,
                    processedFormat: [AVVideoCodecKey: codec]
                )
            }
        } else {
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
        }

        settings.photoQualityPrioritization = .quality
        if let dimensions,
           device.activeFormat.supportedMaxPhotoDimensions.contains(where: {
               $0.width == dimensions.width && $0.height == dimensions.height
           }) {
            settings.maxPhotoDimensions = dimensions
        }
        if device.hasFlash { settings.flashMode = flash ? .on : .off }

        if !mode.requiresRAW && photoOutput.isDepthDataDeliveryEnabled {
            settings.isDepthDataDeliveryEnabled = true
            settings.isDepthDataFiltered = true
            settings.embedsDepthDataInPhoto = true
        }
        if !mode.requiresRAW && photoOutput.isPortraitEffectsMatteDeliveryEnabled {
            settings.isPortraitEffectsMatteDeliveryEnabled = true
            settings.embedsPortraitEffectsMatteInPhoto = true
        }
        if photoOutput.isCameraCalibrationDataDeliverySupported {
            settings.isCameraCalibrationDataDeliveryEnabled = true
        }
        return settings
    }

    private func finishCapture(
        _ bundle: CapturedPhotoBundle,
        mode: CaptureMode,
        adjustments: PhotoAdjustments,
        beauty: BeautySettings
    ) {
        if let error = bundle.error {
            DispatchQueue.main.async {
                self.isCapturing = false
                self.burstCaptureActive = false
                self.burstShotsRemaining = 0
                self.statusMessage = error.localizedDescription
                self.photoDelegate = nil
            }
            return
        }

        guard let source = bundle.processedData ?? bundle.rawData, !source.isEmpty else {
            DispatchQueue.main.async {
                self.isCapturing = false
                self.burstCaptureActive = false
                self.burstShotsRemaining = 0
                self.statusMessage = CameraManagerError.captureFailed.localizedDescription
                self.photoDelegate = nil
            }
            return
        }

        let processed = bundle.processedData
        let outputFileExtension = mode.usesHEIF ? "heic" : "jpg"
        let edited = processed.flatMap {
            PhotoProcessor.render(
                data: $0,
                adjustments: adjustments,
                beauty: beauty,
                preferHEIF: mode.usesHEIF
            )
        }
        let assets = buildPhotoAssets(
            raw: bundle.rawData,
            original: processed,
            edited: edited,
            processedFileExtension: outputFileExtension
        )
        savePhotoAssets(assets) { [weak self] success, message in
            guard let self else { return }
            DispatchQueue.main.async {
                self.isCapturing = false
                self.latestOriginalData = source
                self.latestRawData = bundle.rawData
                self.latestProcessedData = processed
                self.latestOutputIsHEIF = mode.usesHEIF
                if let displayData = edited ?? processed {
                    self.latestPhoto = UIImage(data: displayData)
                } else if let rawData = bundle.rawData {
                    self.latestPhoto = PhotoProcessor.preview(data: rawData)
                }
                self.photoDelegate = nil
                let shouldContinueBurst = self.burstCaptureActive && self.burstShotsRemaining > 0
                self.showEditor = !shouldContinueBurst && (processed != nil || bundle.rawData != nil)
                if shouldContinueBurst {
                    self.burstShotsRemaining -= 1
                    self.statusMessage = "Burst capture — \(self.burstShotsRemaining) frame(s) remaining"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        self.capturePhoto()
                    }
                } else {
                    self.burstCaptureActive = false
                    self.burstShotsRemaining = 0
                    self.statusMessage = success ? message : "Capture made, but saving failed: \(message)"
                }
            }
        }
    }

    private func buildPhotoAssets(
        raw: Data?,
        original: Data?,
        edited: Data?,
        processedFileExtension: String
    ) -> [(Data, String)] {
        var result: [(Data, String)] = []
        if let raw, !raw.isEmpty {
            result.append((raw, "GemPhoto-RAW-\(UUID().uuidString).dng"))
        }
        if let original, !original.isEmpty {
            result.append((original, "GemPhoto-Original-\(UUID().uuidString).\(processedFileExtension)"))
        }
        if let edited, !edited.isEmpty, edited != original {
            result.append((edited, "GemPhoto-Edited-\(UUID().uuidString).\(processedFileExtension)"))
        }
        return result
    }

    private func savePhotoAssets(
        _ assets: [(Data, String)],
        completion: @escaping (Bool, String) -> Void
    ) {
        guard !assets.isEmpty else {
            completion(false, "No image data was returned.")
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(false, CameraManagerError.photosPermissionDenied.localizedDescription)
                return
            }
            PHPhotoLibrary.shared().performChanges {
                for (data, filename) in assets {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = filename
                    request.addResource(with: .photo, data: data, options: options)
                }
            } completionHandler: { success, error in
                completion(success, error?.localizedDescription ?? (success ? "Saved to Photos." : "Photos could not save the capture."))
            }
        }
    }

    func saveEditedPhoto() {
        guard let original = latestProcessedData ?? latestOriginalData else {
            statusMessage = "There is no captured image to edit."
            return
        }
        let snapshot = adjustments
        let beautySnapshot = beauty
        let preferHEIF = latestOutputIsHEIF
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self,
                  let data = PhotoProcessor.render(
                    data: original, adjustments: snapshot, beauty: beautySnapshot, preferHEIF: preferHEIF
                  ) else {
                DispatchQueue.main.async { self?.statusMessage = "The edited image could not be rendered." }
                return
            }
            let fileExtension = preferHEIF ? "heic" : "jpg"
            self.savePhotoAssets([(data, "GemPhoto-Edit-\(UUID().uuidString).\(fileExtension)")]) { success, message in
                DispatchQueue.main.async {
                    self.latestPhoto = UIImage(data: data)
                    self.statusMessage = success ? "Edited copy saved. Original preserved." : message
                }
            }
        }
    }

    func resetEditing() {
        adjustments = PhotoAdjustments()
        beauty = BeautySettings()
        if let data = latestProcessedData, let image = UIImage(data: data) {
            latestPhoto = image
        }
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard histogramEnabled,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        analysisFrameCount += 1
        guard analysisFrameCount % 5 == 0 else { return }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let stepX = max(1, width / 160)
        let stepY = max(1, height / 90)
        var bins = [Double](repeating: 0, count: 32)
        var sampleCount = 0.0
        var clipped = 0.0

        for y in stride(from: 0, to: height, by: stepY) {
            let row = bytes.advanced(by: y * rowBytes)
            for x in stride(from: 0, to: width, by: stepX) {
                let pixel = row.advanced(by: x * 4)
                let blue = Double(pixel[0])
                let green = Double(pixel[1])
                let red = Double(pixel[2])
                let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
                let index = min(31, Int(luminance / 256.0 * 32.0))
                bins[index] += 1
                sampleCount += 1
                if luminance >= 248 { clipped += 1 }
            }
        }
        guard sampleCount > 0 else { return }
        let normalized = bins.map { $0 / sampleCount }
        let highlight = clipped / sampleCount * 100
        DispatchQueue.main.async {
            self.histogram = normalized
            self.highlightPercent = highlight
        }
    }
}

private final class ExposureBracketDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private var frames: [(Int, Data)] = []
    private var captureError: Error?
    private let completion: ([Data], Error?) -> Void

    init(completion: @escaping ([Data], Error?) -> Void) {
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
        guard let data = photo.fileDataRepresentation(), !data.isEmpty else {
            captureError = CameraManagerError.captureFailed
            return
        }
        frames.append((photo.sequenceCount, data))
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error { captureError = error }
        let ordered = frames.sorted { $0.0 < $1.0 }.map(\.1)
        completion(ordered, captureError)
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (CapturedPhotoBundle) -> Void
    private var processedData: Data?
    private var rawData: Data?
    private var captureError: Error?

    init(completion: @escaping (CapturedPhotoBundle) -> Void) {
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
        guard let data = photo.fileDataRepresentation(), !data.isEmpty else {
            captureError = CameraManagerError.captureFailed
            return
        }
        if photo.isRawPhoto { rawData = data }
        else { processedData = data }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error { captureError = error }
        completion(CapturedPhotoBundle(
            processedData: processedData,
            rawData: rawData,
            error: captureError
        ))
    }
}
