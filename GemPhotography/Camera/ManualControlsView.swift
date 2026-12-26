import SwiftUI
import UniformTypeIdentifiers

struct ManualControlsView: View {
    @ObservedObject var camera: CameraManager
    @State private var showingPresetNamePrompt = false
    @State private var isImportingLUT = false
    @State private var newPresetName = ""
    @AppStorage("gemPhotography.preview.zebra.enabled") private var zebraEnabled = false
    @AppStorage("gemPhotography.preview.zebra.threshold") private var zebraThreshold = 0.92
    @AppStorage("gemPhotography.preview.focusPeaking.enabled") private var focusPeakingEnabled = false
    @AppStorage("gemPhotography.preview.focusPeaking.strength") private var focusPeakingStrength = 0.65

    private var previewAssistSettings: PreviewAssistSettings {
        PreviewAssistSettings(
            zebraEnabled: zebraEnabled,
            zebraThreshold: zebraThreshold,
            focusPeakingEnabled: focusPeakingEnabled,
            focusPeakingStrength: focusPeakingStrength
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CameraPreview(
                    session: camera.session,
                    processor: camera.livePreviewProcessor,
                    isFrontCamera: camera.isFrontCamera,
                    previewAssistSettings: previewAssistSettings,
                    onRenderedFPS: { camera.recordPreviewRenderFPS($0) }
                ) { point in
                    camera.focus(at: point)
                }
                .frame(height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 12)
                .padding(.top, 8)

                Form {
                Section("Viewfinder focus & exposure aids") {
                    Toggle("Zebra highlight warning", isOn: $zebraEnabled)
                    if zebraEnabled {
                        valueSlider(
                            "Processed-preview highlight threshold",
                            value: $zebraThreshold,
                            range: 0.70...0.99,
                            suffix: "%",
                            format: { "\(Int($0 * 100))" }
                        )
                    }

                    Toggle("Focus peaking edge assist", isOn: $focusPeakingEnabled)
                    if focusPeakingEnabled {
                        valueSlider(
                            "Peaking strength",
                            value: $focusPeakingStrength,
                            range: 0.2...1.0,
                            suffix: ""
                        )
                    }
                    Text("Zebras mark bright areas in the processed viewfinder at the selected approximate threshold. Focus peaking highlights high-contrast edges as a focusing aid; it is not a sensor focus map. Both overlays are preview-only and are never saved into your photo.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Capture format") {
                    Picker("Format", selection: Binding(
                        get: { camera.captureMode },
                        set: { camera.setCaptureMode($0) }
                    )) {
                        ForEach(camera.availableCaptureModes) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    Picker("Resolution", selection: Binding(
                        get: { camera.selectedResolutionID ?? camera.availableResolutions.last?.id ?? "" },
                        set: { camera.setResolution(id: $0) }
                    )) {
                        ForEach(camera.availableResolutions) { resolution in
                            Text(resolution.title).tag(resolution.id)
                        }
                    }
                    Toggle("Live histogram", isOn: $camera.histogramEnabled)
                    Toggle("RGB colour histogram", isOn: $camera.rgbHistogramEnabled)
                    Text("RGB mode reconstructs colour from the active video output's supported YCbCr matrix/range or BGRA samples. If the active format does not provide colour samples, the display reports RGB N/A. RAW + HEIF saves a separate RAW original and processed image.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Camera controls") {
                    Picker("Flash", selection: Binding(
                        get: { camera.flashMode },
                        set: { camera.setFlashMode($0) }
                    )) {
                        ForEach(PhotoFlashMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .disabled(!camera.isFlashAvailable)

                    Toggle("Live Photo", isOn: Binding(
                        get: { camera.livePhotoEnabled },
                        set: { camera.setLivePhotoEnabled($0) }
                    ))
                    .disabled(!camera.isLivePhotoAvailable || camera.captureMode.requiresRAW)

                    Picker("Capture priority", selection: Binding(
                        get: { camera.capturePriority },
                        set: { camera.setCapturePriority($0) }
                    )) {
                        ForEach(CaptureQualityPriority.allCases) { priority in
                            Text(priority.rawValue).tag(priority)
                        }
                    }

                    Picker("Multi-camera fusion", selection: Binding(
                        get: { camera.fusionMode },
                        set: { camera.setFusionMode($0) }
                    )) {
                        ForEach(VirtualFusionMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .disabled(!camera.supportsVirtualFusion)

                    Toggle("Viewfinder composition grid", isOn: Binding(
                        get: { camera.gridEnabled },
                        set: { camera.gridEnabled = $0; camera.persistCameraSettings() }
                    ))

                    HStack {
                        Button {
                            camera.saveCameraSettings()
                        } label: {
                            Label("Save camera setup", systemImage: "bookmark")
                        }
                        Spacer()
                        Button("Reset camera", role: .destructive) {
                            camera.resetCameraSettings()
                        }
                    }

                    Text("Capture settings are restored when the app opens. Maximum detail asks AVFoundation for its highest supported photo-quality processing. Reduced fusion only changes multi-camera fusion when the active virtual camera supports it; it does not switch off all Apple ISP or Smart HDR processing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Exposure") {
                    valueSlider("Exposure compensation", value: Binding(
                        get: { camera.exposureBias },
                        set: { camera.setExposureBias($0) }
                    ), range: camera.exposureBiasRange, suffix: " EV", format: { String(format: "%+.1f", $0) })
                    .disabled(camera.manualExposureEnabled || camera.exposureLocked)

                    Toggle("Lock auto exposure", isOn: Binding(
                        get: { camera.exposureLocked },
                        set: { camera.setExposureLock($0) }
                    ))
                    .disabled(camera.manualExposureEnabled)

                    Toggle("Automatic exposure", isOn: Binding(
                        get: { !camera.manualExposureEnabled },
                        set: { enabled in
                            if enabled { camera.useAutomaticExposure() }
                            else { camera.setManualISO(camera.manualISO) }
                        }
                    ))
                    valueSlider("ISO", value: Binding(
                        get: { camera.manualISO },
                        set: { camera.setManualISO($0) }
                    ), range: camera.isoRange, suffix: "")
                    valueSlider("Shutter", value: Binding(
                        get: { camera.manualShutter },
                        set: { camera.setManualShutter($0) }
                    ), range: camera.shutterRange, suffix: " s", format: { value in
                        value >= 1 ? String(format: "%.2f", value) : "1/\(Int((1 / value).rounded()))"
                    })
                    .disabled(!camera.manualExposureEnabled)
                }

                Section("Framing") {
                    valueSlider("Zoom", value: Binding(
                        get: { Double(camera.zoomFactor) },
                        set: { camera.setZoom(CGFloat($0)) }
                    ), range: 1...Double(max(camera.currentMaximumZoom, 1)), suffix: "×", format: { String(format: "%.1f", $0) })
                }

                Section("Focus") {
                    Toggle("Automatic focus", isOn: Binding(
                        get: { !camera.manualFocusEnabled },
                        set: { enabled in
                            if enabled { camera.useAutomaticFocus() }
                            else { camera.setManualFocus(camera.focusPosition) }
                        }
                    ))
                    Slider(value: Binding(
                        get: { camera.focusPosition },
                        set: { camera.setManualFocus($0) }
                    ), in: 0...1)
                    .disabled(!camera.manualFocusEnabled)
                    Text("Manual focus is a lens-position control from near to far. Tap the viewfinder to autofocus.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("White balance") {
                    Toggle("Automatic white balance", isOn: Binding(
                        get: { !camera.manualWhiteBalanceEnabled },
                        set: { enabled in
                            if enabled { camera.useAutomaticWhiteBalance() }
                            else { camera.setWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: camera.whiteBalanceTint) }
                        }
                    ))
                    valueSlider("Temperature", value: Binding(
                        get: { camera.whiteBalanceKelvin },
                        set: { camera.setWhiteBalance(kelvin: $0, tint: camera.whiteBalanceTint) }
                    ), range: 2500...10000, suffix: " K", format: { String(Int($0)) })
                    valueSlider("Tint", value: Binding(
                        get: { camera.whiteBalanceTint },
                        set: { camera.setWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: $0) }
                    ), range: -150...150, suffix: "", format: { String(Int($0)) })
                    .disabled(!camera.manualWhiteBalanceEnabled)
                }

                Section("Custom 3D LUT") {
                    if let name = camera.adjustments.customLUTName {
                        HStack {
                            Label(name, systemImage: "cube")
                            Spacer()
                            Text("\(camera.adjustments.customLUTDimension ?? 0)³")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Button("Remove custom LUT", role: .destructive) {
                            camera.removeCubeLUT()
                        }
                    } else {
                        Text("No custom LUT loaded.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        isImportingLUT = true
                    } label: {
                        Label("Import .cube LUT", systemImage: "square.and.arrow.down")
                    }
                    Text("Imports standard 3D .cube LUTs with a 2–64 cube size and the default 0–1 domain. The LUT and its intensity are applied to the live viewfinder and saved edits.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Saved presets") {
                    Button {
                        newPresetName = ""
                        showingPresetNamePrompt = true
                    } label: {
                        Label("Save current look and beauty settings", systemImage: "bookmark")
                    }

                    if camera.savedPresets.isEmpty {
                        Text("Your saved photo recipes will appear here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(camera.savedPresets) { preset in
                            HStack(spacing: 12) {
                                Button {
                                    camera.applyPreset(preset)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(preset.name)
                                            .foregroundStyle(.primary)
                                        Text("\(preset.adjustments.look.rawValue) · Skin \(Int(preset.beauty.skinSmoothing * 100))%")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                                Spacer()
                                Button(role: .destructive) {
                                    camera.deletePreset(preset)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section("Live Photographic Styles") {
                    Picker("Style", selection: Binding(
                        get: { camera.adjustments.look },
                        set: { value in camera.updateAdjustments { $0.look = value } }
                    )) {
                        ForEach(PhotoLook.allCases) { look in
                            Text(look.rawValue).tag(look)
                        }
                    }
                    valueSlider("Style intensity", value: adjustmentBinding(\.lookIntensity), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    Text("Style and colour changes are rendered in the live viewfinder and repeated by the full-resolution edit pipeline. The untouched HEIF/JPEG/RAW capture remains preserved.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Skin & Texture — Live") {
                    valueSlider("Skin smoothing", value: beautyBinding(\.skinSmoothing), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Texture preservation", value: beautyBinding(\.texturePreservation), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Blemish softening", value: beautyBinding(\.blemishSoftening), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("AI background blur (post-capture)", value: beautyBinding(\.backgroundBlur), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    Text("Skin smoothing and blemish reduction update the live viewfinder using a throttled Vision face-landmark mask. This is an approximation: it can miss facial hair, hairlines and difficult skin/background boundaries. Background blur remains post-capture.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Colour Grading") {
                    valueSlider("Exposure", value: adjustmentBinding(\.exposure), range: -2...2, suffix: " EV")
                    valueSlider("Highlights", value: adjustmentBinding(\.highlights), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Shadows", value: adjustmentBinding(\.shadows), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Contrast", value: adjustmentBinding(\.contrast), range: 0.5...1.6, suffix: "")
                    valueSlider("Saturation", value: adjustmentBinding(\.saturation), range: 0...1.8, suffix: "")
                    valueSlider("Temperature", value: adjustmentBinding(\.warmth), range: -1...1, suffix: "")
                    valueSlider("Tint", value: adjustmentBinding(\.tint), range: -1...1, suffix: "")
                    valueSlider("Vibrance", value: adjustmentBinding(\.vibrance), range: -1...1, suffix: "")
                    valueSlider("Skin tone warmth", value: adjustmentBinding(\.skinTone), range: -1...1, suffix: "")
                    valueSlider("Redness reduction", value: adjustmentBinding(\.skinRedness), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Texture detail", value: adjustmentBinding(\.texture), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Glow", value: adjustmentBinding(\.glow), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    valueSlider("Sharpness", value: adjustmentBinding(\.sharpness), range: 0...1, suffix: "")
                    valueSlider("Vignette", value: adjustmentBinding(\.vignette), range: 0...1.2, suffix: "")
                    valueSlider("Film grain", value: adjustmentBinding(\.grainAmount), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    if camera.adjustments.customLUTName != nil {
                        valueSlider("Custom LUT intensity", value: adjustmentBinding(\.customLUTIntensity), range: 0...1, suffix: "%", format: { "\(Int($0 * 100))" })
                    }
                }

                Section("Preview Diagnostics") {
                    HStack {
                        Text("Metal-rendered preview")
                        Spacer()
                        Text(String(format: "%.1f fps", camera.previewFPS))
                            .monospacedDigit()
                    }
                    HStack {
                        Text("Dropped frames")
                        Spacer()
                        Text("\(camera.previewFrameDrops)")
                            .monospacedDigit()
                    }
                    Text("These values measure the current preview session, not a sustained thermal or memory test.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            }
            .navigationTitle("Photography Studio")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .alert("Save photo preset", isPresented: $showingPresetNamePrompt) {
            TextField("Preset name", text: $newPresetName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                camera.savePreset(named: newPresetName)
            }
        } message: {
            Text("Save the current film look, colour settings and beauty adjustments.")
        }
        .fileImporter(
            isPresented: $isImportingLUT,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try result.get().first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                let data = try Data(contentsOf: url)
                camera.importCubeLUT(
                    data: data,
                    name: url.deletingPathExtension().lastPathComponent
                )
            } catch {
                camera.statusMessage = "LUT import failed: \(error.localizedDescription)"
            }
        }
    }

    private func adjustmentBinding(_ keyPath: WritableKeyPath<PhotoAdjustments, Double>) -> Binding<Double> {
        Binding(
            get: { camera.adjustments[keyPath: keyPath] },
            set: { value in camera.updateAdjustments { $0[keyPath: keyPath] = value } }
        )
    }

    private func beautyBinding(_ keyPath: WritableKeyPath<BeautySettings, Double>) -> Binding<Double> {
        Binding(
            get: { camera.beauty[keyPath: keyPath] },
            set: { value in camera.updateBeauty { $0[keyPath: keyPath] = value } }
        )
    }

    private func valueSlider(
        _ title: String,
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
            Slider(value: value, in: range)
        }
    }
}

struct PhotoEditorView: View {
    @ObservedObject var camera: CameraManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let image = camera.latestPhoto {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    } else {
                        ContentUnavailableView("No preview", systemImage: "photo")
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Beauty")
                            .font(.headline)
                        editorSlider("Skin smoothing", keyPath: \.skinSmoothing, isBeauty: true)
                        editorSlider("Texture preservation", keyPath: \.texturePreservation, isBeauty: true)
                        editorSlider("Blemish softening", keyPath: \.blemishSoftening, isBeauty: true)
                        editorSlider("AI background blur", keyPath: \.backgroundBlur, isBeauty: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Framing")
                            .font(.headline)
                        Picker("Crop ratio", selection: Binding(
                            get: { camera.adjustments.aspectRatio },
                            set: { value in camera.updateAdjustments { $0.aspectRatio = value } }
                        )) {
                            ForEach(PhotoAspectRatio.allCases) { ratio in
                                Text(ratio.rawValue).tag(ratio)
                            }
                        }
                        .pickerStyle(.menu)
                        Text("The selected ratio crops the edited export only. Your original capture remains full-frame.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Colour")
                            .font(.headline)
                        Picker("Film look", selection: Binding(
                            get: { camera.adjustments.look },
                            set: { value in camera.updateAdjustments { $0.look = value } }
                        )) {
                            ForEach(PhotoLook.allCases) { look in Text(look.rawValue).tag(look) }
                        }
                        .pickerStyle(.menu)
                        editorSlider("Exposure", keyPath: \.exposure, isBeauty: false, range: -2...2)
                        editorSlider("Contrast", keyPath: \.contrast, isBeauty: false, range: 0.5...1.6)
                        editorSlider("Saturation", keyPath: \.saturation, isBeauty: false, range: 0...1.8)
                        editorSlider("Warmth", keyPath: \.warmth, isBeauty: false, range: -1...1)
                        editorSlider("Vibrance", keyPath: \.vibrance, isBeauty: false, range: -1...1)
                        editorSlider("Film grain", keyPath: \.grainAmount, isBeauty: false, range: 0...1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        camera.saveEditedPhoto()
                    } label: {
                        Label("Save edited copy", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Reset adjustments") { camera.resetEditing() }
                        .buttonStyle(.bordered)
                }
                .padding()
            }
            .navigationTitle("Photo Editor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { camera.showEditor = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func editorSlider(
        _ title: String,
        keyPath: WritableKeyPath<BeautySettings, Double>,
        isBeauty: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(camera.beauty[keyPath: keyPath] * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { camera.beauty[keyPath: keyPath] },
                set: { value in camera.updateBeauty { $0[keyPath: keyPath] = value } }
            ), in: 0...1)
        }
    }

    private func editorSlider(
        _ title: String,
        keyPath: WritableKeyPath<PhotoAdjustments, Double>,
        isBeauty: Bool,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f", camera.adjustments[keyPath: keyPath]))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { camera.adjustments[keyPath: keyPath] },
                set: { value in camera.updateAdjustments { $0[keyPath: keyPath] = value } }
            ), in: range)
        }
    }
}
