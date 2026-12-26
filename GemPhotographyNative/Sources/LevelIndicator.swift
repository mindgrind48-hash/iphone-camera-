import CoreMotion
import SwiftUI

@MainActor
final class CameraLevelModel: ObservableObject {
    @Published private(set) var roll: Double = 0
    @Published private(set) var pitch: Double = 0
    private let motionManager = CMMotionManager()

    func start() {
        guard motionManager.isDeviceMotionAvailable, !motionManager.isDeviceMotionActive else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            self?.roll = motion.attitude.roll
            self?.pitch = motion.attitude.pitch
        }
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
    }

    var isLevel: Bool {
        abs(roll) < 0.025 && abs(pitch) < 0.035
    }
}

struct NativeLevelIndicator: View {
    let roll: Double
    let isLevel: Bool

    var body: some View {
        ZStack {
            Capsule()
                .fill(.white.opacity(0.75))
                .frame(width: 74, height: 1)
            Circle()
                .strokeBorder(.white, lineWidth: 1.5)
                .background(Circle().fill(isLevel ? Color.yellow : Color.black.opacity(0.3)))
                .frame(width: 10, height: 10)
                .offset(x: CGFloat(roll) * 52)
        }
        .frame(width: 86, height: 20)
        .accessibilityLabel(isLevel ? "Camera level" : "Camera not level")
    }
}
