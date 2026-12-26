import SwiftUI

struct ManualControlsView: View {
    @ObservedObject var camera: CameraManager

    var body: some View {
        NavigationStack {
            Form {
                Section("Exposure") {
                    Toggle("Automatic exposure", isOn: Binding(
                        get: { !camera.manualExposureEnabled },
                        set: { enabled in
                            if enabled {
                                camera.useAutomaticExposure()
                            } else {
                                camera.setManualISO(camera.manualISO)
                            }
                        }
                    ))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("ISO")
                            Spacer()
                            Text("\(Int(camera.manualISO))")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { camera.manualISO },
                                set: { camera.setManualISO($0) }
                            ),
                            in: camera.isoRange
                        )
                        .disabled(!camera.manualExposureEnabled)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Shutter")
                            Spacer()
                            Text(shutterLabel(camera.manualShutter))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { camera.manualShutter },
                                set: { camera.setManualShutter($0) }
                            ),
                            in: camera.shutterRange
                        )
                        .disabled(!camera.manualExposureEnabled)
                    }
                }

                Section("Zoom") {
                    HStack {
                        Text("Magnification")
                        Spacer()
                        Text(String(format: "%.1f×", camera.zoomFactor))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { camera.zoomFactor },
                        set: { camera.setZoom($0) }
                    ), in: 1...max(1.01, min(15, camera.zoomFactor < 1 ? 1 : 15)))
                }

                Section {
                    Text("Only controls supported by the active camera are applied. This initial build captures JPEG stills; RAW, ProRAW, HEIF, skin processing and film looks are planned features, not active controls yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("About this build")
                }
            }
            .navigationTitle("Camera Controls")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }

    private func shutterLabel(_ seconds: Double) -> String {
        guard seconds > 0 else { return "—" }
        let denominator = 1.0 / seconds
        if denominator >= 1 {
            return "1/\(Int(denominator.rounded())) s"
        }
        return String(format: "%.2f s", seconds)
    }
}
