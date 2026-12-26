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

enum PhotoLook: String, CaseIterable, Identifiable {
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

struct PhotoAdjustments {
    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var warmth: Double = 0
    var vibrance: Double = 0
    var sharpness: Double = 0.25
    var vignette: Double = 0
    var look: PhotoLook = .natural
}

struct BeautySettings {
    var skinSmoothing: Double = 0
    var texturePreservation: Double = 0.8
    var blemishSoftening: Double = 0
}

struct CapturedPhotoBundle {
    var processedData: Data?
    var rawData: Data?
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
