import AVFoundation
import Foundation

enum CaptureMode: String, CaseIterable, Identifiable {
    case heif = "HEIF"
    case jpeg = "JPEG"
    case bayerRAW = "Bayer RAW"
    case appleProRAW = "Apple ProRAW"
    case rawPlusHEIF = "RAW + HEIF"

    var id: String { rawValue }
    var requiresRAW: Bool {
        self == .bayerRAW || self == .appleProRAW || self == .rawPlusHEIF
    }
    var rawOnly: Bool {
        self == .bayerRAW || self == .appleProRAW
    }
    var usesHEIF: Bool {
        self == .heif || self == .rawPlusHEIF
    }
}

enum PhotoFlashMode: String, CaseIterable, Identifiable, Codable {
    case off = "Off"
    case auto = "Auto"
    case on = "On"
    var id: String { rawValue }
}

enum CaptureQualityPriority: String, CaseIterable, Identifiable, Codable {
    case balanced = "Balanced"
    case maximum = "Maximum detail"
    var id: String { rawValue }
}

enum VirtualFusionMode: String, CaseIterable, Identifiable, Codable {
    case automatic = "Automatic fusion"
    case reduced = "Reduced fusion"
    var id: String { rawValue }
}

struct CameraPreferences: Codable {
    var captureMode: String = CaptureMode.heif.rawValue
    var flashMode: String = PhotoFlashMode.off.rawValue
    var resolutionMegapixels: Int = 0
    var livePhotoEnabled: Bool = false
    var histogramEnabled: Bool = true
    var gridEnabled: Bool = false
    var qualityPriority: String = CaptureQualityPriority.maximum.rawValue
    var fusionMode: String = VirtualFusionMode.automatic.rawValue
}

enum CameraPreferencesStorage {
    private static let key = "com.mindgrind48hash.gemphotography.cameraPreferences"

    static func load() -> CameraPreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let preferences = try? JSONDecoder().decode(CameraPreferences.self, from: data) else {
            return CameraPreferences()
        }
        return preferences
    }

    static func save(_ preferences: CameraPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

enum PhotoLook: String, CaseIterable, Identifiable, Codable {
    case natural = "Natural"
    case vivid = "Vivid"
    case warm = "Warm"
    case cool = "Cool"
    case richContrast = "Rich"
    case cinematic = "Cinematic"
    case chrome = "Chrome"
    case faded = "Faded"
    case mono = "Mono"
    case noir = "Noir"

    var id: String { rawValue }
}

enum PhotoAspectRatio: String, CaseIterable, Identifiable, Codable {
    case original = "Original"
    case square = "1:1"
    case fourThree = "4:3"
    case threeTwo = "3:2"
    case sixteenNine = "16:9"
    case fourFive = "4:5"
    case nineSixteen = "9:16"

    var id: String { rawValue }

    var numericRatio: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1
        case .fourThree: return 4.0 / 3.0
        case .threeTwo: return 3.0 / 2.0
        case .sixteenNine: return 16.0 / 9.0
        case .fourFive: return 4.0 / 5.0
        case .nineSixteen: return 9.0 / 16.0
        }
    }
}

struct PhotoAdjustments: Codable {
    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var warmth: Double = 0
    var vibrance: Double = 0
    var sharpness: Double = 0.25
    var vignette: Double = 0
    var grainAmount: Double = 0
    var look: PhotoLook = .natural
    var aspectRatio: PhotoAspectRatio = .original
    var customLUTName: String? = nil
    var customLUTDimension: Int? = nil
    var customLUTData: Data? = nil
}

struct BeautySettings: Codable {
    var skinSmoothing: Double = 0
    var texturePreservation: Double = 0.8
    var blemishSoftening: Double = 0
    var backgroundBlur: Double = 0
}

struct CapturedPhotoBundle {
    var processedData: Data?
    var rawData: Data?
    var livePhotoMovieURL: URL?
    var error: Error?
}

struct PhotoResolution: Identifiable, Hashable {
    let width: Int32
    let height: Int32

    var id: String { "\(width)x\(height)" }
    var megapixels: Int { Int((Double(width) * Double(height) / 1_000_000).rounded()) }
    var title: String { "\(megapixels) MP" }

    var dimensions: CMVideoDimensions {
        CMVideoDimensions(width: width, height: height)
    }
}

struct PhotoPreset: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var createdAt: Date = Date()
    var adjustments: PhotoAdjustments
    var beauty: BeautySettings

    static func == (lhs: PhotoPreset, rhs: PhotoPreset) -> Bool {
        lhs.id == rhs.id
    }
}

enum PhotoPresetStorage {
    private static let storageKey = "com.mindgrind48hash.gemphotography.photoPresets"

    static func load() -> [PhotoPreset] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let presets = try? JSONDecoder().decode([PhotoPreset].self, from: data) else {
            return []
        }
        return presets.sorted { $0.createdAt > $1.createdAt }
    }

    static func save(_ presets: [PhotoPreset]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
