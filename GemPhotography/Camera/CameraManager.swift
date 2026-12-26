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
    @Published var flashMode: PhotoFlashMode = .off
    @Published var isFlashAvailable = false
    @Published var isLivePhotoAvailable = false
    @Published var livePhotoEnabled = false
    @Published var gridEnabled = false
    @Published var capturePriority: CaptureQualityPriority = .maximum
    @Published var fusionMode: VirtualFusionMode = .automatic
    @Published var supportsVirtualFusion = false
    @Published var selectedResolutionMegapixels = 0
    @Published var currentMaximumZoom: CGFloat = 15
    @Published var previewFPS: Double = 0
    @Published var previewFrameDrops = 0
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
    @Published var redHistogram: [Double] = Array(repeating: 0, count: 32)
    @Published var greenHistogram: [Double] = Array(repeating: 0, count: 32)
    @Published var blueHistogram: [Double] = Array(repeating: 0, count: 32)
    @Published var highlightPercent: Double = 0
    @Published var histogramEnabled = true
    @Published var rgbHistogramEnabled = false
    @Published var rgbHistogramAvailable = false
    @Published var adjustments = PhotoAdjustments()
    @Published var beauty = BeautySettings()
    @Published var savedPresets: [PhotoPreset] = PhotoPresetStorage.load()
    @Published var availableFlashModes: [String] = ["Off"]

    private let sessionQueue = DispatchQueue(label: "com.gemphotography.camera.session", qos: .userInitiated)
    private let analysisQueue = DispatchQueue(label: "com.gemphotography.camera.analysis", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    let livePreviewProcessor = LivePreviewProcessor()
    private var currentInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var rearDevices: [AVCaptureDevice] = []
    private var photoDelegate: PhotoCaptureDelegate?
    private var bracketDelegate: ExposureBracketDelegate?
    private var didConfigureSession = false
    private var analysisFrameCount = 0
    private var selectedDimensions: CMVideoDimensions?
    private var bayerRAWSupportByCamera: [String: Bool] = [:]
    private var didRestoreCameraPreferences = false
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
        // Start with Bayer RAW enabled. Apple ProRAW is switched on only when selected;
        // these are distinct capture-pipeline configurations.
        photoOutput.isAppleProRAWEnabled = false
        if photoOutput.isDepthDataDeliverySupported {
            photoOutput.isDepthDataDeliveryEnabled = true
        }
        if photoOutput.isPortraitEffectsMatteDeliverySupported {
            photoOutput.isPortraitEffectsMatteDeliveryEnabled = true
        }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        // Use a native bi-planar camera format; avoid per-frame BGRA conversion and bandwidth.
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        ]
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            videoOutput.setSampleBufferDelegate(self, queue: analysisQueue)
        }

        currentInput = input
        currentDevice = device
        configureVideoOutputConnection(for: device)
        rearDevices = Self.discoverRearCameras()
        selectedDimensions = Self.largestPhotoDimensions(for: device)
        if let selectedDimensions {
            photoOutput.maxPhotoDimensions = selectedDimensions
        }
        session.commitConfiguration()

        // Live Photo support must be enabled before the first startRunning call.
        if photoOutput.isLivePhotoCaptureSupported {
            photoOutput.isLivePhotoCaptureEnabled = true
            photoOutput.isLivePhotoAutoTrimmingEnabled = true
        }

        didConfigureSession = true
        publishCapabilities(for: device)
    }

    private func configureVideoOutputConnection(for device: AVCaptureDevice) {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = device.position == .front
        }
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
        if rawTypes.contains(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }) {
            bayerRAWSupportByCamera[device.uniqueID] = true
        }
        let hasBayer = bayerRAWSupportByCamera[device.uniqueID] ??
            rawTypes.contains(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
        let hasProRAW = photoOutput.isAppleProRAWSupported
        let codecs = photoOutput.availablePhotoCodecTypes
        let supportedNames = Set(CapturePolicy.availableModeNames(
            supportsHEIF: codecs.contains(.hevc),
            supportsJPEG: codecs.contains(.jpeg),
            supportsBayerRAW: hasBayer,
            supportsProRAW: hasProRAW
        ))
        let modes = CaptureMode.allCases.filter { supportedNames.contains($0.rawValue) }
        let dimensions = Self.outputResolutionChoices(for: device)
        let minISO = Double(device.activeFormat.minISO)
        let maxISO = Double(device.activeFormat.maxISO)
        let minShutter = device.activeFormat.minExposureDuration.seconds
        let maxShutter = device.activeFormat.maxExposureDuration.seconds
        let minBias = Double(device.minExposureTargetBias)
        let maxBias = Double(device.maxExposureTargetBias)
        let currentBias = Double(device.exposureTargetBias)
        let bracketCount = photoOutput.maxBracketedCapturePhotoCount
        let flashAvailable = device.hasFlash && !photoOutput.supportedFlashModes.isEmpty
        let livePhotoSupported = photoOutput.isLivePhotoCaptureSupported &&
            photoOutput.isLivePhotoCaptureEnabled
        let virtualFusionSupported = photoOutput.isVirtualDeviceFusionSupported
        let maximumZoom = device.maxAvailableVideoZoomFactor

        DispatchQueue.main.async {
            self.isFrontCamera = device.position == .front
            self.selectedLensID = device.uniqueID
            self.availableLenses = device.position == .back ? lensChoices : []
            self.isFlashAvailable = flashAvailable
            self.maxBracketedCapturePhotoCount = bracketCount
            self.zoomFactor = device.videoZoomFactor
            self.currentMaximumZoom = maximumZoom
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
            self.availableResolutions = dimensions
            self.isLivePhotoAvailable = livePhotoSupported
            self.supportsVirtualFusion = virtualFusionSupported

            if !self.didRestoreCameraPreferences {
                self.restoreCameraPreferencesIfNeeded()
            } else {
                if !modes.contains(self.captureMode) {
                    self.captureMode = modes.first ?? .jpeg
                }
                if !livePhotoSupported { self.livePhotoEnabled = false }
                if !dimensions.contains(where: { $0.id == self.selectedResolutionID }) {
                    let preferred = dimensions.last
                    self.selectedResolutionID = preferred?.id
                    self.selectedResolutionMegapixels = preferred?.megapixels ?? 0
                }
            }
        }
    }

    private static func outputResolutionChoices(for device: AVCaptureDevice) -> [PhotoResolution] {
        guard let maximum = largestPhotoDimensions(for: device) else { return [] }
        let pixelCount = Double(maximum.width) * Double(maximum.height)
        let maximumMP = max(1, Int(pixelCount / 1_000_000))
        let options = CapturePolicy.resolutionMegapixelOptions(maxMegapixels: maximumMP)
        let aspectRatio = Double(maximum.width) / Double(maximum.height)

        return options.map { megapixels in
            if megapixels == maximumMP {
                return PhotoResolution(width: maximum.width, height: maximum.height)
            }
            let targetPixels = Double(megapixels) * 1_000_000
            var width = Int((sqrt(targetPixels * aspectRatio)).rounded())
            width = max(2, (width / 2) * 2)
            let heightValue = Int((targetPixels / Double(width)).rounded())
            let height = max(2, (heightValue / 2) * 2)
            return PhotoResolution(width: Int32(width), height: Int32(height))
        }
    }

    private func restoreCameraPreferencesIfNeeded() {
        guard !didRestoreCameraPreferences else { return }
        didRestoreCameraPreferences = true
        let preferences = CameraPreferencesStorage.load()

        if let mode = CaptureMode(rawValue: preferences.captureMode),
           availableCaptureModes.contains(mode) {
            setCaptureMode(mode)
        }
        if let flash = PhotoFlashMode(rawValue: preferences.flashMode) {
            flashMode = flash
            flashEnabled = flash == .on
        }
        if let savedAdjustments = preferences.photoAdjustments {
            adjustments = savedAdjustments
        }
        if let savedBeauty = preferences.beautySettings {
            beauty = savedBeauty
        }
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        if let resolution = availableResolutions.first(where: {
            $0.megapixels == preferences.resolutionMegapixels
        }) ?? availableResolutions.last {
            selectedResolutionID = resolution.id
            selectedResolutionMegapixels = resolution.megapixels
        }
        livePhotoEnabled = preferences.livePhotoEnabled &&
            isLivePhotoAvailable && !captureMode.requiresRAW
        histogramEnabled = preferences.histogramEnabled
        gridEnabled = preferences.gridEnabled
        capturePriority = CaptureQualityPriority(rawValue: preferences.qualityPriority) ?? .maximum
        fusionMode = VirtualFusionMode(rawValue: preferences.fusionMode) ?? .automatic
    }

    func recordPreviewRenderFPS(_ fps: Double) {
        DispatchQueue.main.async {
            self.previewFPS = max(0, fps)
        }
    }

    func persistCameraSettings() {
        CameraPreferencesStorage.save(CameraPreferences(
            captureMode: captureMode.rawValue,
            flashMode: flashMode.rawValue,
            resolutionMegapixels: selectedResolutionMegapixels,
            livePhotoEnabled: livePhotoEnabled,
            histogramEnabled: histogramEnabled,
            gridEnabled: gridEnabled,
            qualityPriority: capturePriority.rawValue,
            fusionMode: fusionMode.rawValue,
            photoAdjustments: adjustments,
            beautySettings: beauty
        ))
    }

    func saveCameraSettings() {
        persistCameraSettings()
        statusMessage = "Camera setup saved. It will be restored next time."
    }

    func resetCameraSettings() {
        CameraPreferencesStorage.reset()
        setFlashMode(.off)
        livePhotoEnabled = false
        histogramEnabled = true
        gridEnabled = false
        capturePriority = .maximum
        fusionMode = .automatic
        adjustments = PhotoAdjustments()
        beauty = BeautySettings()
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        if availableCaptureModes.contains(.heif) { setCaptureMode(.heif) }
        if let maximum = availableResolutions.last { setResolution(id: maximum.id) }
        useAutomaticExposure()
        useAutomaticWhiteBalance()
        useAutomaticFocus()
        persistCameraSettings()
        statusMessage = "Camera settings reset to defaults."
    }

    func setCapturePriority(_ priority: CaptureQualityPriority) {
        capturePriority = priority
        persistCameraSettings()
        statusMessage = "Capture priority: \(priority.rawValue)"
    }

    func setFusionMode(_ mode: VirtualFusionMode) {
        fusionMode = mode
        persistCameraSettings()
        statusMessage = supportsVirtualFusion
            ? "Multi-camera fusion: \(mode.rawValue)"
            : "This camera does not support virtual-camera fusion controls."
    }

    func toggleLivePhoto() {
        setLivePhotoEnabled(!livePhotoEnabled)
    }

    func setLivePhotoEnabled(_ enabled: Bool) {
        guard !enabled || isLivePhotoAvailable else {
            statusMessage = "Live Photo is not supported by the active camera configuration."
            return
        }
        guard !enabled || !captureMode.requiresRAW else {
            statusMessage = "Switch to HEIF or JPEG before enabling Live Photo."
            return
        }
        livePhotoEnabled = enabled
        persistCameraSettings()
        statusMessage = enabled ? "Live Photo enabled." : "Live Photo disabled."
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
        let wasRunning = session.isRunning
        if wasRunning { session.stopRunning() }

        do {
            let newInput = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            let previousInput = currentInput
            if let previousInput { session.removeInput(previousInput) }

            guard session.canAddInput(newInput) else {
                if let previousInput, session.canAddInput(previousInput) {
                    session.addInput(previousInput)
                }
                session.commitConfiguration()
                throw CameraManagerError.cannotAddInput
            }

            session.addInput(newInput)
            currentInput = newInput
            currentDevice = device
            livePreviewProcessor.invalidateFaceMask()
            configureVideoOutputConnection(for: device)
            selectedDimensions = Self.largestPhotoDimensions(for: device)
            if let selectedDimensions {
                photoOutput.maxPhotoDimensions = selectedDimensions
            }
            session.commitConfiguration()

            // Camera changes can alter ProRAW and Live Photo support. Configure
            // both pipeline options while stopped, before restarting the session.
            if photoOutput.isAppleProRAWEnabled && !photoOutput.isAppleProRAWSupported {
                photoOutput.isAppleProRAWEnabled = false
            }
            if photoOutput.isLivePhotoCaptureSupported {
                photoOutput.isLivePhotoCaptureEnabled = true
                photoOutput.isLivePhotoAutoTrimmingEnabled = true
            } else {
                photoOutput.isLivePhotoCaptureEnabled = false
            }

            if wasRunning { session.startRunning() }
            rearDevices = Self.discoverRearCameras()
            publishCapabilities(for: device)
            DispatchQueue.main.async {
                self.statusMessage = "Ready"
                self.flashEnabled = false
            }
        } catch {
            if wasRunning && !session.isRunning {
                session.startRunning()
            }
            DispatchQueue.main.async { self.statusMessage = error.localizedDescription }
        }
    }

    func setResolution(id: String) {
        guard let value = availableResolutions.first(where: { $0.id == id }) else { return }
        selectedResolutionID = value.id
        selectedResolutionMegapixels = value.megapixels
        persistCameraSettings()
        statusMessage = "Processed output size set to \(value.megapixels) MP. The untouched original is preserved."
    }

    func setCaptureMode(_ mode: CaptureMode) {
        guard availableCaptureModes.contains(mode) else {
            statusMessage = CameraManagerError.unsupportedCaptureMode(mode.rawValue).localizedDescription
            return
        }
        if mode.requiresRAW && livePhotoEnabled { livePhotoEnabled = false }

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }

            func reconfigureProRAW(_ enabled: Bool) {
                guard self.photoOutput.isAppleProRAWEnabled != enabled else { return }
                let wasRunning = self.session.isRunning
                if wasRunning { self.session.stopRunning() }
                self.photoOutput.isAppleProRAWEnabled =
                    enabled && self.photoOutput.isAppleProRAWSupported
                if wasRunning { self.session.startRunning() }
            }

            // Never leave ProRAW enabled while requesting ordinary HEIF/JPEG or
            // Bayer RAW. RAW + HEIF prefers Bayer RAW, falling back to ProRAW only
            // when the active camera has no Bayer RAW format.
            reconfigureProRAW(mode == .appleProRAW)
            if mode == .rawPlusHEIF {
                let hasBayer = self.photoOutput.availableRawPhotoPixelFormatTypes.contains {
                    AVCapturePhotoOutput.isBayerRAWPixelFormat($0)
                }
                if !hasBayer && self.photoOutput.isAppleProRAWSupported {
                    reconfigureProRAW(true)
                }
            }

            let rawTypes = self.photoOutput.availableRawPhotoPixelFormatTypes
            let supported: Bool
            switch mode {
            case .bayerRAW:
                supported = !self.photoOutput.isAppleProRAWEnabled &&
                    rawTypes.contains(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
            case .appleProRAW:
                supported = self.photoOutput.isAppleProRAWEnabled &&
                    rawTypes.contains(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            case .rawPlusHEIF:
                supported = rawTypes.contains(where: {
                    AVCapturePhotoOutput.isBayerRAWPixelFormat($0) ||
                    AVCapturePhotoOutput.isAppleProRAWPixelFormat($0)
                })
            default:
                supported = true
            }

            DispatchQueue.main.async {
                guard supported else {
                    self.statusMessage = CameraManagerError.unsupportedCaptureMode(mode.rawValue).localizedDescription
                    return
                }
                self.captureMode = mode
                self.persistCameraSettings()
                self.statusMessage = "Capture mode set to \(mode.rawValue)."
            }
            self.publishCapabilities(for: device)
        }
    }

    func setZoom(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let minimum = device.minAvailableVideoZoomFactor
            let maximum = device.maxAvailableVideoZoomFactor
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

    func setFlashMode(_ mode: PhotoFlashMode) {
        guard isFlashAvailable || mode == .off else {
            statusMessage = "The rear LED flash is not available on the selected camera."
            return
        }
        flashMode = mode
        flashEnabled = mode == .on
        persistCameraSettings()
        statusMessage = "Flash: \(mode.rawValue)"
    }

    func toggleFlash() {
        setFlashMode(flashMode == .off ? .on : .off)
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
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        persistCameraSettings()
        statusMessage = "Imported LUT: \(name)"
    }

    func removeCubeLUT() {
        adjustments.customLUTData = nil
        adjustments.customLUTDimension = nil
        adjustments.customLUTName = nil
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        persistCameraSettings()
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
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        persistCameraSettings()
        statusMessage = "Applied preset: \(preset.name)"
    }

    func deletePreset(_ preset: PhotoPreset) {
        savedPresets.removeAll { $0.id == preset.id }
        PhotoPresetStorage.save(savedPresets)
        statusMessage = "Deleted preset: \(preset.name)"
    }

    func updateAdjustments(_ update: (inout PhotoAdjustments) -> Void) {
        update(&adjustments)
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        persistCameraSettings()
    }

    func updateBeauty(_ update: (inout BeautySettings) -> Void) {
        update(&beauty)
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        persistCameraSettings()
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
                let requestedFlash: AVCaptureDevice.FlashMode
                switch self.flashMode {
                case .off: requestedFlash = .off
                case .auto: requestedFlash = .auto
                case .on: requestedFlash = .on
                }
                if self.photoOutput.supportedFlashModes.contains(requestedFlash) {
                    settings.flashMode = requestedFlash
                }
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
        let flashSnapshot = flashMode
        let livePhotoSnapshot = livePhotoEnabled && isLivePhotoAvailable && !modeSnapshot.requiresRAW
        let outputMegapixelsSnapshot = selectedResolutionMegapixels
        let qualitySnapshot = capturePriority
        let fusionSnapshot = fusionMode
        let resolutionSnapshot = selectedDimensions

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                let livePhotoURL = livePhotoSnapshot
                    ? FileManager.default.temporaryDirectory
                        .appendingPathComponent("GemLive-\(UUID().uuidString).mov")
                    : nil
                let settings = try self.makePhotoSettings(
                    mode: modeSnapshot,
                    device: device,
                    flashMode: flashSnapshot,
                    dimensions: resolutionSnapshot,
                    livePhotoMovieURL: livePhotoURL,
                    qualityPriority: qualitySnapshot,
                    fusionMode: fusionSnapshot
                )
                let delegate = PhotoCaptureDelegate { [weak self] bundle in
                    guard let self else { return }
                    DispatchQueue.global(qos: .userInitiated).async {
                        self.finishCapture(
                            bundle, mode: modeSnapshot,
                            adjustments: adjustmentSnapshot, beauty: beautySnapshot,
                            outputMegapixels: outputMegapixelsSnapshot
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
        flashMode: PhotoFlashMode,
        dimensions: CMVideoDimensions?,
        livePhotoMovieURL: URL?,
        qualityPriority: CaptureQualityPriority,
        fusionMode: VirtualFusionMode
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
                guard photoOutput.isAppleProRAWEnabled else {
                    throw CameraManagerError.unsupportedCaptureMode(mode.rawValue)
                }
                rawType = rawFormats.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            case .bayerRAW:
                guard !photoOutput.isAppleProRAWEnabled else {
                    throw CameraManagerError.unsupportedCaptureMode(mode.rawValue)
                }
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

        settings.photoQualityPrioritization =
            qualityPriority == .maximum ? .quality : .balanced

        // maxPhotoDimensions applies to processed images. RAW formats use the
        // dimensions selected by the raw capture pipeline.
        if !mode.requiresRAW, let dimensions,
           device.activeFormat.supportedMaxPhotoDimensions.contains(where: {
               $0.width == dimensions.width && $0.height == dimensions.height
           }) {
            settings.maxPhotoDimensions = dimensions
        }

        let requestedFlash: AVCaptureDevice.FlashMode
        switch flashMode {
        case .off: requestedFlash = .off
        case .auto: requestedFlash = .auto
        case .on: requestedFlash = .on
        }
        if device.hasFlash && photoOutput.supportedFlashModes.contains(requestedFlash) {
            settings.flashMode = requestedFlash
        }

        if let livePhotoMovieURL, photoOutput.isLivePhotoCaptureEnabled, !mode.requiresRAW {
            settings.livePhotoMovieFileURL = livePhotoMovieURL
        }

        if photoOutput.isVirtualDeviceFusionSupported {
            settings.isAutoVirtualDeviceFusionEnabled = fusionMode == .automatic
        }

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
        beauty: BeautySettings,
        outputMegapixels: Int
    ) {
        if let error = bundle.error {
            if let movieURL = bundle.livePhotoMovieURL {
                try? FileManager.default.removeItem(at: movieURL)
            }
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
            if let movieURL = bundle.livePhotoMovieURL {
                try? FileManager.default.removeItem(at: movieURL)
            }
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
        // A DNG may be rendered to a separate companion for preview/editing,
        // but the original RAW bytes are always saved independently and untouched.
        let renderSource = processed ?? bundle.rawData
        let edited = renderSource.flatMap {
            PhotoProcessor.render(
                data: $0,
                adjustments: adjustments,
                beauty: beauty,
                preferHEIF: mode.usesHEIF,
                outputMegapixels: outputMegapixels
            )
        }
        let assets = buildPhotoAssets(
            raw: bundle.rawData,
            original: processed,
            edited: edited,
            processedFileExtension: outputFileExtension
        )
        savePhotoAssets(assets, livePhotoMovieURL: bundle.livePhotoMovieURL) { [weak self] success, message in
            guard let self else { return }
            DispatchQueue.main.async {
                self.isCapturing = false
                self.latestOriginalData = source
                self.latestRawData = bundle.rawData
                self.latestProcessedData = processed ?? bundle.rawData
                self.latestOutputIsHEIF = mode.usesHEIF
                if let displayData = edited ?? processed {
                    self.latestPhoto = UIImage(data: displayData)
                } else if let rawData = bundle.rawData {
                    self.latestPhoto = PhotoProcessor.preview(data: rawData)
                }
                self.photoDelegate = nil
                let shouldContinueBurst = self.burstCaptureActive && self.burstShotsRemaining > 0
                // Keep the live camera viewfinder visible after every capture.
                // The latest-photo thumbnail opens the editor only when requested.
                self.showEditor = false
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
        livePhotoMovieURL: URL? = nil,
        completion: @escaping (Bool, String) -> Void
    ) {
        guard !assets.isEmpty else {
            if let livePhotoMovieURL { try? FileManager.default.removeItem(at: livePhotoMovieURL) }
            completion(false, "No image data was returned.")
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                if let livePhotoMovieURL { try? FileManager.default.removeItem(at: livePhotoMovieURL) }
                completion(false, CameraManagerError.photosPermissionDenied.localizedDescription)
                return
            }

            PHPhotoLibrary.shared().performChanges {
                var remainingAssets = assets[...]
                if let livePhotoMovieURL,
                   FileManager.default.fileExists(atPath: livePhotoMovieURL.path),
                   let first = remainingAssets.first {
                    let request = PHAssetCreationRequest.forAsset()
                    let photoOptions = PHAssetResourceCreationOptions()
                    photoOptions.originalFilename = first.1
                    request.addResource(with: .photo, data: first.0, options: photoOptions)

                    let videoOptions = PHAssetResourceCreationOptions()
                    videoOptions.originalFilename = livePhotoMovieURL.lastPathComponent
                    request.addResource(with: .pairedVideo, fileURL: livePhotoMovieURL, options: videoOptions)
                    remainingAssets = remainingAssets.dropFirst()
                }

                for (data, filename) in remainingAssets {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = filename
                    request.addResource(with: .photo, data: data, options: options)
                }
            } completionHandler: { success, error in
                if let livePhotoMovieURL {
                    try? FileManager.default.removeItem(at: livePhotoMovieURL)
                }
                completion(
                    success,
                    error?.localizedDescription ?? (success ? "Saved to Photos." : "Photos could not save the capture.")
                )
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
                    data: original,
                    adjustments: snapshot,
                    beauty: beautySnapshot,
                    preferHEIF: preferHEIF,
                    outputMegapixels: self.selectedResolutionMegapixels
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
        livePreviewProcessor.update(adjustments: adjustments, beauty: beauty)
        persistCameraSettings()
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
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // This is the actual per-frame live image path. It consumes one frame and
        // publishes one latest result; it never queues unbounded image work.
        livePreviewProcessor.process(pixelBuffer: pixelBuffer)

        guard histogramEnabled else { return }
        analysisFrameCount += 1
        guard analysisFrameCount % 5 == 0 else { return }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let pixelFormat = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let planar = CVPixelBufferIsPlanar(pixelBuffer)
        let planeCount = planar ? CVPixelBufferGetPlaneCount(pixelBuffer) : 0
        let isBiPlanar420 = planeCount >= 2 &&
            (pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ||
             pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        let isBGRA = !planar && pixelFormat == kCVPixelFormatType_32BGRA
        let supportsRGB = isBiPlanar420 || isBGRA

        let lumaBase = planar
            ? CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
            : CVPixelBufferGetBaseAddress(pixelBuffer)
        guard let lumaBase else { return }

        let width = planar ? CVPixelBufferGetWidthOfPlane(pixelBuffer, 0) : CVPixelBufferGetWidth(pixelBuffer)
        let height = planar ? CVPixelBufferGetHeightOfPlane(pixelBuffer, 0) : CVPixelBufferGetHeight(pixelBuffer)
        let lumaRowBytes = planar ? CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0) : CVPixelBufferGetBytesPerRow(pixelBuffer)
        let lumaBytes = lumaBase.assumingMemoryBound(to: UInt8.self)
        let stepX = max(1, width / 160)
        let stepY = max(1, height / 90)
        let isVideoRange = pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

        var chromaBytes: UnsafeMutablePointer<UInt8>?
        var chromaRowBytes = 0
        var chromaWidth = 0
        if isBiPlanar420,
           let chromaBase = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 1) {
            chromaBytes = chromaBase.assumingMemoryBound(to: UInt8.self)
            chromaRowBytes = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 1)
            chromaWidth = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1)
        }

        let matrixName = (CMGetAttachment(
            sampleBuffer,
            key: kCVImageBufferYCbCrMatrixKey,
            attachmentModeOut: nil
        ) as? String) ?? "ITU_R_709_2"

        var lumaBins = [Double](repeating: 0, count: 32)
        var redBins = [Double](repeating: 0, count: 32)
        var greenBins = [Double](repeating: 0, count: 32)
        var blueBins = [Double](repeating: 0, count: 32)
        var sampleCount = 0.0
        var rgbSampleCount = 0.0
        var clipped = 0.0

        for y in stride(from: 0, to: height, by: stepY) {
            let lumaRow = lumaBytes.advanced(by: y * lumaRowBytes)
            let chromaRow = chromaBytes.map { $0.advanced(by: (y / 2) * chromaRowBytes) }

            for x in stride(from: 0, to: width, by: stepX) {
                let rawLuma: Double
                if isBGRA {
                    let pixelOffset = x * 4
                    let blue = Double(lumaRow[pixelOffset])
                    let green = Double(lumaRow[pixelOffset + 1])
                    let red = Double(lumaRow[pixelOffset + 2])
                    rawLuma = 0.0722 * blue + 0.7152 * green + 0.2126 * red
                } else {
                    rawLuma = Double(lumaRow[x])
                }
                let luminance = isVideoRange
                    ? max(0, min(255, (rawLuma - 16) * 255 / 219))
                    : rawLuma
                let lumaIndex = min(31, Int(luminance / 256.0 * 32.0))
                lumaBins[lumaIndex] += 1
                sampleCount += 1
                if luminance >= 248 { clipped += 1 }

                guard rgbHistogramEnabled, supportsRGB else { continue }

                let rgb: (red: Double, green: Double, blue: Double)
                if isBiPlanar420,
                   let chromaRow,
                   (x / 2) * 2 + 1 < chromaWidth * 2 {
                    let chromaOffset = (x / 2) * 2
                    let cb = Double(chromaRow[chromaOffset])
                    let cr = Double(chromaRow[chromaOffset + 1])
                    rgb = CapturePolicy.yCbCrToRGB(
                        y: rawLuma,
                        cb: cb,
                        cr: cr,
                        matrix: matrixName,
                        isVideoRange: isVideoRange
                    )
                } else if isBGRA {
                    let pixelOffset = x * 4
                    let blue = Double(lumaRow[pixelOffset]) / 255
                    let green = Double(lumaRow[pixelOffset + 1]) / 255
                    let red = Double(lumaRow[pixelOffset + 2]) / 255
                    rgb = (red: red, green: green, blue: blue)
                } else {
                    continue
                }

                redBins[min(31, Int(rgb.red * 32))] += 1
                greenBins[min(31, Int(rgb.green * 32))] += 1
                blueBins[min(31, Int(rgb.blue * 32))] += 1
                rgbSampleCount += 1
            }
        }

        guard sampleCount > 0 else { return }
        let normalizedLuma = lumaBins.map { $0 / sampleCount }
        let normalizedRed = rgbSampleCount > 0 ? redBins.map { $0 / rgbSampleCount } : nil
        let normalizedGreen = rgbSampleCount > 0 ? greenBins.map { $0 / rgbSampleCount } : nil
        let normalizedBlue = rgbSampleCount > 0 ? blueBins.map { $0 / rgbSampleCount } : nil
        let highlight = clipped / sampleCount * 100
        let rgbAvailable = normalizedRed != nil

        DispatchQueue.main.async {
            self.histogram = normalizedLuma
            self.highlightPercent = highlight
            self.rgbHistogramAvailable = rgbAvailable
            if let normalizedRed, let normalizedGreen, let normalizedBlue {
                self.redHistogram = normalizedRed
                self.greenHistogram = normalizedGreen
                self.blueHistogram = normalizedBlue
            }
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didDrop sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        DispatchQueue.main.async {
            self.previewFrameDrops += 1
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
    private var livePhotoMovieURL: URL?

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
        didFinishRecordingLivePhotoMovieForEventualFileAt outputFileURL: URL,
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
        if let error { captureError = error }
        completion(CapturedPhotoBundle(
            processedData: processedData,
            rawData: rawData,
            livePhotoMovieURL: livePhotoMovieURL,
            error: captureError
        ))
    }
}
