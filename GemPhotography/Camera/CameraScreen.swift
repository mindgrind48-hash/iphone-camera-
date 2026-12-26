import AVFoundation
import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraManager()
    @State private var showManualControls = false
    @State private var showPhotoLibrary = false
    @State private var zoomAtGestureStart: CGFloat = 1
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
        ZStack {
            Color.black.ignoresSafeArea()

            if !showManualControls && !camera.showEditor && !showPhotoLibrary {
                CameraPreview(
                    session: camera.session,
                    processor: camera.livePreviewProcessor,
                    isFrontCamera: camera.isFrontCamera,
                    previewAssistSettings: previewAssistSettings,
                    onRenderedFPS: { camera.recordPreviewRenderFPS($0) }
                ) { devicePoint in
                    camera.focus(at: devicePoint)
                }
                .ignoresSafeArea()
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            camera.setZoom(zoomAtGestureStart * value.magnification)
                        }
                        .onEnded { _ in zoomAtGestureStart = camera.zoomFactor }
                )
            }

            if camera.gridEnabled {
                ViewfinderGrid()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 10) {
                topBar
                cameraInfo
                histogramPanel
                Spacer(minLength: 14)
                quickControls
                if !camera.availableLenses.isEmpty && !camera.isFrontCamera {
                    lensSelector
                }
                captureBar
                statusBar
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 5)
        }
        .task { camera.start() }
        .onDisappear { camera.stop() }
        .sheet(isPresented: $showManualControls) {
            ManualControlsView(camera: camera)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $camera.showEditor) {
            PhotoEditorView(camera: camera)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPhotoLibrary) {
            PhotoLibraryView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        HStack(spacing: 9) {
            Button { camera.switchCamera() } label: {
                Image(systemName: "camera.rotate")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.52), in: Circle())
            }
            .accessibilityLabel("Switch front and rear camera")

            Menu {
                Button("Flash off") { camera.setFlashMode(.off) }
                Button("Flash auto") { camera.setFlashMode(.auto) }
                Button("Flash on") { camera.setFlashMode(.on) }
            } label: {
                Image(systemName: camera.flashMode == .off ? "bolt.slash" :
                        camera.flashMode == .auto ? "bolt.badge.a" : "bolt.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.52), in: Circle())
            }
            .disabled(!camera.isFlashAvailable)
            .accessibilityLabel("Flash mode")

            Spacer(minLength: 4)
            VStack(spacing: 2) {
                Text("GEM PHOTOGRAPHY")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.4)
                Text(camera.isFrontCamera ? "FRONT CAMERA" : "REAR CAMERA")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .foregroundStyle(.white)
            Spacer(minLength: 4)

            Button { showPhotoLibrary = true } label: {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.52), in: Circle())
            }
            .accessibilityLabel("Open photo library")

            Button { showManualControls = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.52), in: Circle())
            }
            .accessibilityLabel("Photography studio settings")
        }
    }

    private var cameraInfo: some View {
        HStack(spacing: 8) {
            Text(camera.captureMode.rawValue.uppercased())
            Text("•")
            Text("\(camera.selectedResolutionMegapixels) MP")
            if camera.livePhotoEnabled {
                Text("•")
                Label("LIVE", systemImage: "livephoto")
            }
            Spacer()
            Text(camera.capturePriority.rawValue.uppercased())
            Text("•")
            Text(String(format: "%.0f FPS", camera.previewFPS))
        }
        .font(.system(size: 9, weight: .bold, design: .monospaced))
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(.black.opacity(0.42), in: Capsule())
    }

    private var histogramPanel: some View {
        HStack(spacing: 10) {
            Text("LIVE")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
            if camera.rgbHistogramEnabled {
                if camera.rgbHistogramAvailable {
                    RGBHistogramView(
                        red: camera.redHistogram,
                        green: camera.greenHistogram,
                        blue: camera.blueHistogram
                    )
                    .frame(height: 30)
                } else {
                    HistogramView(values: camera.histogram)
                        .frame(height: 30)
                        .opacity(0.45)
                }
            } else {
                HistogramView(values: camera.histogram)
                    .frame(height: 30)
            }
            if camera.rgbHistogramEnabled && !camera.rgbHistogramAvailable {
                Text("RGB N/A")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.yellow)
            } else if camera.highlightPercent > 1.0 {
                Text("CLIP \(Int(camera.highlightPercent))%")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.yellow)
            } else if !camera.rgbHistogramEnabled {
                Text("LUMA")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 11))
        .opacity(camera.histogramEnabled ? 1 : 0)
        .allowsHitTesting(false)
    }

    private var quickControls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(camera.availableCaptureModes) { mode in
                        Button(mode.rawValue) { camera.setCaptureMode(mode) }
                    }
                } label: {
                    quickChip(camera.captureMode.rawValue, icon: "camera")
                }

                Menu {
                    ForEach(camera.availableResolutions) { resolution in
                        Button("\(resolution.megapixels) MP") {
                            camera.setResolution(id: resolution.id)
                        }
                    }
                } label: {
                    quickChip("\(camera.selectedResolutionMegapixels) MP", icon: "viewfinder")
                }

                Button {
                    camera.toggleLivePhoto()
                } label: {
                    quickChip("Live", icon: camera.livePhotoEnabled ? "livephoto" : "livephoto.slash",
                              active: camera.livePhotoEnabled)
                }
                .disabled(!camera.isLivePhotoAvailable || camera.captureMode.requiresRAW)

                Button {
                    camera.gridEnabled.toggle()
                    camera.persistCameraSettings()
                } label: {
                    quickChip("Grid", icon: "grid", active: camera.gridEnabled)
                }

                Menu {
                    ForEach(CaptureQualityPriority.allCases) { priority in
                        Button(priority.rawValue) { camera.setCapturePriority(priority) }
                    }
                    Divider()
                    ForEach(VirtualFusionMode.allCases) { mode in
                        Button(mode.rawValue) { camera.setFusionMode(mode) }
                    }
                } label: {
                    quickChip("Quality", icon: "dial.high")
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func quickChip(_ title: String, icon: String, active: Bool = false) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(active ? .black : .white)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(active ? Color.white : Color.black.opacity(0.48), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(active ? 0.9 : 0.2), lineWidth: 1))
    }

    private var lensSelector: some View {
        HStack(spacing: 9) {
            ForEach(camera.availableLenses) { lens in
                Button { camera.selectLens(id: lens.id) } label: {
                    Text(lens.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(camera.selectedLensID == lens.id ? .black : .white)
                        .frame(minWidth: 46, minHeight: 36)
                        .background(
                            camera.selectedLensID == lens.id ? Color.white : Color.black.opacity(0.48),
                            in: Capsule()
                        )
                }
                .accessibilityLabel("Select \(lens.title) lens")
            }
        }
        .padding(6)
        .background(.black.opacity(0.38), in: Capsule())
    }

    private var captureBar: some View {
        HStack(alignment: .center) {
            Button {
                if camera.latestPhoto != nil {
                    camera.showEditor = true
                } else {
                    showPhotoLibrary = true
                }
            } label: {
                Group {
                    if let latestPhoto = camera.latestPhoto {
                        Image(uiImage: latestPhoto).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 19))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.62), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(camera.latestPhoto == nil ? "Open photo library" : "Edit latest photo")
            .frame(maxWidth: .infinity)

            Button { camera.capturePhoto() } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 74, height: 74)
                    Circle().fill(.white).frame(width: 60, height: 60)
                    if camera.isCapturing { ProgressView().tint(.black) }
                }
            }
            .disabled(!camera.isCameraReady || camera.isCapturing)
            .accessibilityLabel("Take photograph")
            .frame(maxWidth: .infinity)

            Menu {
                Button("Capture now") { camera.capturePhoto() }
                Button("5-shot burst") { camera.captureBurst(count: 5) }
                Button("3-second timer") { camera.capturePhoto(after: 3) }
                Button("5-second timer") { camera.capturePhoto(after: 5) }
                Button("10-second timer") { camera.capturePhoto(after: 10) }
                Divider()
                Button("3-shot exposure bracket (-2 / 0 / +2 EV)") {
                    camera.captureExposureBracket()
                }
                .disabled(camera.maxBracketedCapturePhotoCount < 3)
            } label: {
                Image(systemName: "timer")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(.black.opacity(0.48), in: Circle())
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 1)
    }

    private var statusBar: some View {
        Text(camera.statusMessage)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(.black.opacity(0.4), in: Capsule())
    }
}

private struct HistogramView: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let maxValue = max(values.max() ?? 0, 0.0001)
            let barWidth = size.width / CGFloat(values.count)
            for (index, value) in values.enumerated() {
                let height = CGFloat(value / maxValue) * size.height
                let rect = CGRect(
                    x: CGFloat(index) * barWidth,
                    y: size.height - height,
                    width: max(1, barWidth - 1),
                    height: height
                )
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(.white.opacity(0.82)))
            }
        }
        .accessibilityLabel("Live luminance histogram")
    }
}

private struct RGBHistogramView: View {
    let red: [Double]
    let green: [Double]
    let blue: [Double]

    var body: some View {
        Canvas { context, size in
            let maximum = max(
                (red + green + blue).max() ?? 0,
                0.0001
            )
            let channels: [([Double], Color)] = [
                (red, .red),
                (green, .green),
                (blue, .blue)
            ]

            for (values, color) in channels where !values.isEmpty {
                var path = Path()
                for (index, value) in values.enumerated() {
                    let denominator = CGFloat(max(values.count - 1, 1))
                    let x = CGFloat(index) / denominator * size.width
                    let y = size.height - CGFloat(value / maximum) * size.height
                    let point = CGPoint(x: x, y: y)
                    if index == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }
                context.stroke(path, with: .color(color.opacity(0.92)), lineWidth: 1.35)
            }
        }
        .accessibilityLabel("Live red, green and blue colour histograms")
    }
}

private struct ViewfinderGrid: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for fraction in [1.0 / 3.0, 2.0 / 3.0] {
                let x = size.width * fraction
                let y = size.height * fraction
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.52)), lineWidth: 0.7)
        }
    }
}
