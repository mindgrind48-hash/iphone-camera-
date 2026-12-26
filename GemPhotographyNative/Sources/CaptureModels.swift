import AVFoundation
import Foundation

enum NativeCaptureMode: String, CaseIterable, Identifiable {
    case photo = "PHOTO"
    case portrait = "PORTRAIT"
    case video = "VIDEO"

    var id: String { rawValue }
}

enum NativePhotoFormat: String, CaseIterable, Identifiable {
    case heif = "HEIF"
    case jpeg = "JPEG"
    case bayerRAW = "BAYER RAW"
    case rawPlusHEIF = "RAW + HEIF"
    case appleProRAW = "APPLE PRORAW"

    var id: String { rawValue }

    var requiresRAW: Bool {
        self == .bayerRAW || self == .rawPlusHEIF || self == .appleProRAW
    }

    var usesHEIF: Bool {
        self != .jpeg
    }

    var rawOnly: Bool {
        self == .bayerRAW || self == .appleProRAW
    }
}

enum NativeFlashMode: String, CaseIterable, Identifiable {
    case off = "Off"
    case auto = "Auto"
    case on = "On"

    var id: String { rawValue }

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .auto: return .auto
        case .on: return .on
        }
    }
}

enum NativePhotoAspect: String, CaseIterable, Identifiable {
    case fourThree = "4:3"
    case sixteenNine = "16:9"
    case square = "1:1"

    var id: String { rawValue }

    var ratio: CGFloat {
        switch self {
        case .fourThree: return 3.0 / 4.0
        case .sixteenNine: return 9.0 / 16.0
        case .square: return 1
        }
    }
}

enum NativeTimer: Int, CaseIterable, Identifiable {
    case off = 0
    case three = 3
    case ten = 10

    var id: Int { rawValue }
    var title: String { self == .off ? "Off" : "\(rawValue)s" }
}

enum NativeBurstMode: Int, CaseIterable, Identifiable {
    case off = 1
    case three = 3
    case five = 5
    case ten = 10

    var id: Int { rawValue }
    var title: String { self == .off ? "Off" : "\(rawValue) shots" }
}

enum NativeVideoResolution: String, CaseIterable, Identifiable {
    case fourK = "4K"
    case fullHD = "1080p"

    var id: String { rawValue }

    var sessionPreset: AVCaptureSession.Preset {
        switch self {
        case .fourK: return .hd4K3840x2160
        case .fullHD: return .hd1920x1080
        }
    }
}

struct NativeCameraPreferences: Codable {
    var flashMode = NativeFlashMode.off.rawValue
    var photoFormat = NativePhotoFormat.heif.rawValue
    var photoAspect = NativePhotoAspect.fourThree.rawValue
    var timerSeconds = 0
    var livePhotoEnabled = false
    var gridEnabled = false
    var levelEnabled = true
    var histogramEnabled = false
    var mirrorFrontPhotos = false
    var selectedMode = NativeCaptureMode.photo.rawValue
    var selectedMegapixels = 24
    var videoFrameRate: Int? = nil
    var videoResolution: String? = nil
    var burstCount: Int? = nil
    var photoEffects: NativePhotoEffects? = nil
}

enum NativePhotoLook: String, CaseIterable, Identifiable, Codable {
    case standard = "Standard"
    case softSkin = "Soft Skin"
    case glow = "Glow"
    case film = "Film"
    case vivid = "Vivid"
    case warm = "Warm"
    case cool = "Cool"
    case mono = "Mono"
    case noir = "Noir"

    var id: String { rawValue }
}

struct NativePhotoEffects: Codable {
    var look: NativePhotoLook = .standard
    var skinSmoothing: Double = 0
    var texturePreservation: Double = 0.82
    var blemishSoftening: Double = 0
    var glowIntensity: Double = 0
    var grainIntensity: Double = 0

    var isActive: Bool {
        look != .standard ||
        skinSmoothing > 0.001 ||
        blemishSoftening > 0.001 ||
        glowIntensity > 0.001 ||
        grainIntensity > 0.001
    }
}
