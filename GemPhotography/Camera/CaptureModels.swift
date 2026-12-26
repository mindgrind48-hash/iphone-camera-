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
    var photoAdjustments: PhotoAdjustments? = nil
    var beautySettings: BeautySettings? = nil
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
    case naturalReference = "Natural Reference"
    case softPortrait = "Soft Portrait"
    case vivid = "Vivid"
    case warm = "Warm"
    case cool = "Cool"
    case richContrast = "Rich Contrast"
    case cinematic = "Cinematic"
    case chrome = "Chrome"
    case faded = "Faded"
    case film = "Film"
    case goldenGlow = "Golden Glow"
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
    var tint: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0
    var vibrance: Double = 0
    var skinTone: Double = 0
    var skinRedness: Double = 0
    var texture: Double = 0
    var glow: Double = 0
    var sharpness: Double = 0.25
    var vignette: Double = 0
    var grainAmount: Double = 0
    var lookIntensity: Double = 1
    var customLUTIntensity: Double = 1
    var look: PhotoLook = .natural
    var aspectRatio: PhotoAspectRatio = .original
    var customLUTName: String? = nil
    var customLUTDimension: Int? = nil
    var customLUTData: Data? = nil

    private enum CodingKeys: String, CodingKey {
        case exposure, contrast, saturation, warmth, tint, highlights, shadows
        case vibrance, skinTone, skinRedness, texture, glow, sharpness, vignette
        case grainAmount, lookIntensity, customLUTIntensity, look, aspectRatio
        case customLUTName, customLUTDimension, customLUTData
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try values.decodeIfPresent(Double.self, forKey: .exposure) ?? 0
        contrast = try values.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        saturation = try values.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
        warmth = try values.decodeIfPresent(Double.self, forKey: .warmth) ?? 0
        tint = try values.decodeIfPresent(Double.self, forKey: .tint) ?? 0
        highlights = try values.decodeIfPresent(Double.self, forKey: .highlights) ?? 0
        shadows = try values.decodeIfPresent(Double.self, forKey: .shadows) ?? 0
        vibrance = try values.decodeIfPresent(Double.self, forKey: .vibrance) ?? 0
        skinTone = try values.decodeIfPresent(Double.self, forKey: .skinTone) ?? 0
        skinRedness = try values.decodeIfPresent(Double.self, forKey: .skinRedness) ?? 0
        texture = try values.decodeIfPresent(Double.self, forKey: .texture) ?? 0
        glow = try values.decodeIfPresent(Double.self, forKey: .glow) ?? 0
        sharpness = try values.decodeIfPresent(Double.self, forKey: .sharpness) ?? 0.25
        vignette = try values.decodeIfPresent(Double.self, forKey: .vignette) ?? 0
        grainAmount = try values.decodeIfPresent(Double.self, forKey: .grainAmount) ?? 0
        lookIntensity = try values.decodeIfPresent(Double.self, forKey: .lookIntensity) ?? 1
        customLUTIntensity = try values.decodeIfPresent(Double.self, forKey: .customLUTIntensity) ?? 1
        look = try values.decodeIfPresent(PhotoLook.self, forKey: .look) ?? .natural
        aspectRatio = try values.decodeIfPresent(PhotoAspectRatio.self, forKey: .aspectRatio) ?? .original
        customLUTName = try values.decodeIfPresent(String.self, forKey: .customLUTName)
        customLUTDimension = try values.decodeIfPresent(Int.self, forKey: .customLUTDimension)
        customLUTData = try values.decodeIfPresent(Data.self, forKey: .customLUTData)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(exposure, forKey: .exposure)
        try values.encode(contrast, forKey: .contrast)
        try values.encode(saturation, forKey: .saturation)
        try values.encode(warmth, forKey: .warmth)
        try values.encode(tint, forKey: .tint)
        try values.encode(highlights, forKey: .highlights)
        try values.encode(shadows, forKey: .shadows)
        try values.encode(vibrance, forKey: .vibrance)
        try values.encode(skinTone, forKey: .skinTone)
        try values.encode(skinRedness, forKey: .skinRedness)
        try values.encode(texture, forKey: .texture)
        try values.encode(glow, forKey: .glow)
        try values.encode(sharpness, forKey: .sharpness)
        try values.encode(vignette, forKey: .vignette)
        try values.encode(grainAmount, forKey: .grainAmount)
        try values.encode(lookIntensity, forKey: .lookIntensity)
        try values.encode(customLUTIntensity, forKey: .customLUTIntensity)
        try values.encode(look, forKey: .look)
        try values.encode(aspectRatio, forKey: .aspectRatio)
        try values.encodeIfPresent(customLUTName, forKey: .customLUTName)
        try values.encodeIfPresent(customLUTDimension, forKey: .customLUTDimension)
        try values.encodeIfPresent(customLUTData, forKey: .customLUTData)
    }
}

struct PreviewAssistSettings: Equatable {
    var zebraEnabled: Bool = false
    var zebraThreshold: Double = 0.92
    var focusPeakingEnabled: Bool = false
    var focusPeakingStrength: Double = 0.65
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
    var megapixels: Int { Int(Double(width) * Double(height) / 1_000_000) }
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
