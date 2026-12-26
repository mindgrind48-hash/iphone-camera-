import SwiftUI

@main
struct GemPhotographyNativeApp: App {
    @StateObject private var camera = CameraCaptureService()

    var body: some Scene {
        WindowGroup {
            CameraScreen(camera: camera)
                .preferredColorScheme(.dark)
        }
    }
}
