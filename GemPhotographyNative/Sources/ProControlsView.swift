import SwiftUI

struct NativeProControlsView: View {
    @ObservedObject var camera: CameraCaptureService

    var body: some View {
        NavigationStack {
            Form {
                Section("Capture") {
                    Picker("Photo format", selection: Binding(
                        get: { camera.photoFormat },
                        set: { camera.setPhotoFormat($0) }
                    )) {
                        ForEach(camera.availablePhotoFormats) { format in
                            Text(format.rawValue).tag(format)
                        }
                    }

                    Picker("Resolution", selection: Binding(
                        get: { camera.selectedMegapixels },
                        set: { camera.setMegapixels($0) }
                    )) {
                        ForEach(camera.availableMegapixels, id: \.self) { mp in
                            Text("\(mp) MP").tag(mp)
                        }
                    }

                    Picker("Burst", selection: Binding(
                        get: { camera.burstMode },
                        set: { camera.setBurstMode($0) }
                    )) {
                        ForEach(NativeBurstMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .disabled(camera.captureMode == .video || camera.livePhotoEnabled)

                    Picker("Aspect ratio", selection: Binding(
                        get: { camera.photoAspect },
                        set: { camera.setAspect($0) }
                    )) {
                        ForEach(NativePhotoAspect.allCases) { aspect in
                            Text(aspect.rawValue).tag(aspect)
                        }
                    }
                    .disabled(!camera.canSelectPhotoAspect)
                    Text("Aspect cropping is disabled in Portrait and Live Photo modes to keep embedded depth/matte and paired-video resources intact. Video uses its native 16:9 frame.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if camera.captureMode == .video {
                        Picker("Video resolution", selection: Binding(
                            get: { camera.videoResolution },
                            set: { camera.setVideoResolution($0) }
                        )) {
                            ForEach(NativeVideoResolution.allCases) { resolution in
                                Text(resolution.rawValue).tag(resolution)
                            }
                        }

                        Picker("Video frame rate", selection: Binding(
                            get: { camera.videoFrameRate },
                            set: { camera.setVideoFrameRate($0) }
                        )) {
                            ForEach(camera.availableVideoFrameRates, id: \.self) { fps in
                                Text("\(fps) FPS").tag(fps)
                            }
                        }
                        Text("Frame rates are filtered from the active camera format after selecting 4K or 1080p. High-frame-rate options appear only when the iPhone camera reports support.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Toggle("Live Photo", isOn: Binding(
                        get: { camera.livePhotoEnabled },
                        set: { camera.setLivePhotoEnabled($0) }
                    ))
                    .disabled(!camera.isLivePhotoAvailable || camera.photoFormat.requiresRAW || camera.captureMode != .photo)

                    Toggle("Grid", isOn: Binding(
                        get: { camera.gridEnabled },
                        set: {
                            camera.gridEnabled = $0
                            camera.persistPreferences()
                        }
                    ))
                    Toggle("Level", isOn: Binding(
                        get: { camera.levelEnabled },
                        set: {
                            camera.levelEnabled = $0
                            camera.persistPreferences()
                        }
                    ))
                    Toggle("Histogram", isOn: Binding(
                        get: { camera.histogramEnabled },
                        set: {
                            camera.histogramEnabled = $0
                            camera.persistPreferences()
                        }
                    ))
                }

                Section("Photographic Styles & retouching") {
                    Picker("Photo look", selection: Binding(
                        get: { camera.photoEffects.look },
                        set: {
                            camera.photoEffects.look = $0
                            camera.persistPreferences()
                        }
                    )) {
                        ForEach(NativePhotoLook.allCases) { look in
                            Text(look.rawValue).tag(look)
                        }
                    }

                    effectSlider(
                        title: "Soft Skin",
                        value: Binding(
                            get: { camera.photoEffects.skinSmoothing },
                            set: {
                                camera.photoEffects.skinSmoothing = $0
                                camera.persistPreferences()
                            }
                        )
                    )
                    effectSlider(
                        title: "Texture preservation",
                        value: Binding(
                            get: { camera.photoEffects.texturePreservation },
                            set: {
                                camera.photoEffects.texturePreservation = $0
                                camera.persistPreferences()
                            }
                        )
                    )
                    effectSlider(
                        title: "Blemish softening",
                        value: Binding(
                            get: { camera.photoEffects.blemishSoftening },
                            set: {
                                camera.photoEffects.blemishSoftening = $0
                                camera.persistPreferences()
                            }
                        )
                    )
                    effectSlider(
                        title: "Glow",
                        value: Binding(
                            get: { camera.photoEffects.glowIntensity },
                            set: {
                                camera.photoEffects.glowIntensity = $0
                                camera.persistPreferences()
                            }
                        )
                    )
                    effectSlider(
                        title: "Film grain",
                        value: Binding(
                            get: { camera.photoEffects.grainIntensity },
                            set: {
                                camera.photoEffects.grainIntensity = $0
                                camera.persistPreferences()
                            }
                        )
                    )

                    Button("Reset photo effects", role: .destructive) {
                        camera.photoEffects = NativePhotoEffects()
                        camera.persistPreferences()
                    }

                    Text("Effects are processed after capture into a second photo; the untouched processed original is kept. These effects are independent recreations, not Apple's private Photographic Styles 3 engine. They do not affect the live viewfinder, Bayer RAW/ProRAW originals, Portrait depth captures or Live Photo motion.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Exposure") {
                    HStack {
                        Text("Lens aperture")
                        Spacer()
                        Text(camera.apertureLabel)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text("The iPhone 17 Pro Max main camera has a fixed ƒ/1.78 aperture. This is shown for reference; the iPhone 18 Pro's physical variable-aperture control cannot be reproduced by software.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Toggle("Automatic exposure", isOn: Binding(
                        get: { !camera.manualExposureEnabled },
                        set: { enabled in
                            if enabled { camera.setAutomaticExposure() }
                            else { camera.setManualExposure(iso: camera.iso, shutter: camera.shutterSeconds) }
                        }
                    ))

                    controlSlider(
                        title: "Exposure compensation",
                        value: Binding(get: { camera.exposureBias }, set: { camera.setExposureBias($0) }),
                        range: camera.minimumExposureBias...camera.maximumExposureBias,
                        suffix: " EV"
                    )
                    .disabled(camera.manualExposureEnabled)

                    controlSlider(
                        title: "ISO",
                        value: Binding(get: { camera.iso }, set: {
                            camera.setManualExposure(iso: $0, shutter: camera.shutterSeconds)
                        }),
                        range: camera.minimumISO...camera.maximumISO,
                        suffix: ""
                    )
                    .disabled(!camera.manualExposureEnabled)

                    controlSlider(
                        title: "Shutter",
                        value: Binding(get: { camera.shutterSeconds }, set: {
                            camera.setManualExposure(iso: camera.iso, shutter: $0)
                        }),
                        range: camera.minimumShutterSeconds...camera.maximumShutterSeconds,
                        suffix: " s",
                        format: { $0 >= 1 ? String(format: "%.2f", $0) : "1/\(Int((1 / $0).rounded()))" }
                    )
                    .disabled(!camera.manualExposureEnabled)
                }

                Section("Focus") {
                    Toggle("Automatic focus", isOn: Binding(
                        get: { !camera.manualFocusEnabled },
                        set: { enabled in
                            if enabled { camera.setAutomaticFocus() }
                            else { camera.setManualFocus(camera.focusPosition) }
                        }
                    ))
                    controlSlider(
                        title: "Focus distance",
                        value: Binding(get: { camera.focusPosition }, set: { camera.setManualFocus($0) }),
                        range: 0...1,
                        suffix: ""
                    )
                    .disabled(!camera.manualFocusEnabled)
                    Text("Tap the viewfinder to focus and expose at that point. Manual focus is a lens-position control.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("White balance") {
                    Toggle("Automatic white balance", isOn: Binding(
                        get: { !camera.manualWhiteBalanceEnabled },
                        set: { enabled in
                            if enabled { camera.setAutomaticWhiteBalance() }
                            else { camera.setWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: camera.whiteBalanceTint) }
                        }
                    ))
                    controlSlider(
                        title: "Temperature",
                        value: Binding(get: { camera.whiteBalanceKelvin }, set: {
                            camera.setWhiteBalance(kelvin: $0, tint: camera.whiteBalanceTint)
                        }),
                        range: 2500...10000,
                        suffix: " K",
                        format: { "\(Int($0))" }
                    )
                    .disabled(!camera.manualWhiteBalanceEnabled)
                    controlSlider(
                        title: "Tint",
                        value: Binding(get: { camera.whiteBalanceTint }, set: {
                            camera.setWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: $0)
                        }),
                        range: -150...150,
                        suffix: "",
                        format: { String(format: "%+.0f", $0) }
                    )
                    .disabled(!camera.manualWhiteBalanceEnabled)
                }

                Section("Selfie and preserve settings") {
                    Toggle("Mirror front-camera photos", isOn: Binding(
                        get: { camera.mirrorFrontPhotos },
                        set: { camera.setMirrorFrontPhotos($0) }
                    ))
                    Button("Reset camera settings", role: .destructive) {
                        camera.resetPreferences()
                    }
                }
            }
            .navigationTitle("Camera Controls")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @Environment(\.dismiss) private var dismiss

    private func effectSlider(title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...1)
        }
        .padding(.vertical, 3)
    }

    private func controlSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String,
        format: ((Double) -> String)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text((format?(value.wrappedValue) ?? String(format: "%.2f", value.wrappedValue)) + suffix)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: safeRange(range))
        }
        .padding(.vertical, 3)
    }

    private func safeRange(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
        let lower = min(range.lowerBound, range.upperBound)
        let upper = max(range.lowerBound, range.upperBound)
        return lower == upper ? lower...(lower + 0.0001) : lower...upper
    }
}
