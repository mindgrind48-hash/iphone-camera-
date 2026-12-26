import PhotosUI
import SwiftUI

struct CameraScreen: View {
    @ObservedObject var camera: CameraCaptureService
    @StateObject private var level = CameraLevelModel()
    @State private var showingProControls = false
    @State private var showingLibrary = false
    @State private var showingFlashOptions = false
    @State private var showingFormatOptions = false
    @State private var showingTimerOptions = false
    @State private var showingBurstOptions = false
    @State private var showingAspectOptions = false
    @State private var zoomAtGestureStart: Double = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topControls
                    .padding(.horizontal, 18)
                    .padding(.top, 5)

                quickControlStrip
                    .padding(.top, 14)
                    .padding(.horizontal, 18)

                Spacer(minLength: 8)

                viewfinder
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Spacer(minLength: 7)

                zoomSelector
                    .padding(.bottom, 12)

                modeSelector
                    .padding(.bottom, 16)

                captureControls
                    .padding(.horizontal, 22)
                    .padding(.bottom, 11)

                bottomTools
                    .padding(.horizontal, 26)
                    .padding(.bottom, 8)
            }

            if let countdown = camera.countdown {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    Text("\(countdown)")
                        .font(.system(size: 94, weight: .light, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.45), radius: 10)
                }
                .transition(.opacity)
                .onTapGesture { camera.cancelCountdown() }
            }

            VStack {
                Spacer()
                Text(camera.statusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(.bottom, 8)
            }
            .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            camera.start()
            if camera.levelEnabled { level.start() }
        }
        .onDisappear {
            camera.stop()
            level.stop()
        }
        .onChange(of: camera.levelEnabled) { _, enabled in
            if enabled { level.start() } else { level.stop() }
        }
        .onChange(of: camera.isFrontCamera) { _, _ in
            zoomAtGestureStart = camera.zoomFactor
        }
        .sheet(isPresented: $showingProControls) {
            NativeProControlsView(camera: camera)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingLibrary) {
            NativePhotoLibraryView(latestPhoto: camera.latestPhoto)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .confirmationDialog("Flash", isPresented: $showingFlashOptions, titleVisibility: .visible) {
            ForEach(NativeFlashMode.allCases) { mode in
                Button(mode.rawValue) { camera.setFlashMode(mode) }
            }
        }
        .confirmationDialog("Photo format", isPresented: $showingFormatOptions, titleVisibility: .visible) {
            ForEach(camera.availablePhotoFormats) { format in
                Button(format.rawValue) { camera.setPhotoFormat(format) }
            }
        }
        .confirmationDialog("Timer", isPresented: $showingTimerOptions, titleVisibility: .visible) {
            ForEach(NativeTimer.allCases) { timer in
                Button(timer.title) { camera.setTimer(timer) }
            }
        }
        .confirmationDialog("Burst", isPresented: $showingBurstOptions, titleVisibility: .visible) {
            ForEach(NativeBurstMode.allCases) { mode in
                Button(mode.title) { camera.setBurstMode(mode) }
            }
        }
        .confirmationDialog("Aspect ratio", isPresented: $showingAspectOptions, titleVisibility: .visible) {
            ForEach(NativePhotoAspect.allCases) { aspect in
                Button(aspect.rawValue) { camera.setAspect(aspect) }
            }
        }
    }

    private var topControls: some View {
        HStack(spacing: 15) {
            Button {
                showingFlashOptions = true
            } label: {
                Image(systemName: camera.flashMode == .off ? "bolt.slash" : camera.flashMode == .auto ? "bolt.badge.a" : "bolt.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(camera.isFlashAvailable ? .white : .white.opacity(0.35))
                    .frame(width: 38, height: 38)
            }
            .disabled(!camera.isFlashAvailable)
            .accessibilityLabel("Flash mode")

            Button {
                camera.setLivePhotoEnabled(!camera.livePhotoEnabled)
            } label: {
                Image(systemName: camera.livePhotoEnabled ? "livephoto" : "livephoto.slash")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(camera.livePhotoEnabled ? .yellow : .white.opacity(camera.isLivePhotoAvailable ? 1 : 0.35))
                    .frame(width: 38, height: 38)
            }
            .disabled(!camera.isLivePhotoAvailable || camera.photoFormat.requiresRAW || camera.captureMode != .photo)
            .accessibilityLabel("Live Photo")

            Spacer()

            VStack(spacing: 2) {
                Text(camera.captureMode == .video ? "\(camera.videoResolution.rawValue) · \(camera.videoFrameRate) FPS" : "\(camera.selectedMegapixels) MP")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                if camera.captureMode != .video {
                    Text(camera.photoFormat.rawValue)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(.black.opacity(0.36), in: Capsule())

            Spacer()

            Button {
                showingProControls = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
            }
            .accessibilityLabel("Camera controls")

            Button {
                camera.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
            }
            .accessibilityLabel("Switch camera")
        }
        .buttonStyle(.plain)
    }

    private var quickControlStrip: some View {
        HStack(spacing: 0) {
            quickControl(title: "TIMER", value: camera.timer.title) {
                showingTimerOptions = true
            }
            Spacer(minLength: 8)
            quickControl(title: "BURST", value: camera.burstMode == .off ? "Off" : "\(camera.burstMode.rawValue)") {
                showingBurstOptions = true
            }
            .disabled(camera.captureMode == .video || camera.livePhotoEnabled)
            Spacer(minLength: 8)
            quickControl(title: "FORMAT", value: camera.photoFormat == .appleProRAW ? "RAW" : camera.photoFormat.rawValue) {
                showingFormatOptions = true
            }
            Spacer(minLength: 8)
            quickControl(title: "RATIO", value: camera.photoAspect.rawValue) {
                showingAspectOptions = true
            }
            .disabled(!camera.canSelectPhotoAspect)
            Spacer(minLength: 8)
            quickControl(title: "GRID", value: camera.gridEnabled ? "On" : "Off") {
                camera.gridEnabled.toggle()
                camera.persistPreferences()
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(.black.opacity(0.28), in: Capsule())
    }

    private func quickControl(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                Text(value)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(minWidth: 48)
        }
        .buttonStyle(.plain)
    }

    private var viewfinder: some View {
        GeometryReader { geometry in
            NativeCameraPreview(camera: camera)
                .aspectRatio(camera.previewAspectRatio, contentMode: .fit)
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            camera.setZoom(zoomAtGestureStart * Double(value.magnification))
                        }
                        .onEnded { _ in
                            zoomAtGestureStart = camera.zoomFactor
                        }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if camera.gridEnabled {
                        CompositionGrid()
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .center) {
                    if camera.levelEnabled {
                        NativeLevelIndicator(roll: level.roll, isLevel: level.isLevel)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if camera.histogramEnabled {
                        HistogramOverlay(values: camera.histogram)
                            .padding(9)
                    }
                }
                .clipped()
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private var zoomSelector: some View {
        HStack(spacing: 11) {
            ForEach(camera.zoomStops, id: \.self) { value in
                Button {
                    zoomAtGestureStart = value
                    camera.setZoom(value)
                } label: {
                    Text(value == value.rounded() ? "\(Int(value))×" : String(format: "%.1f×", value))
                        .font(.system(size: 12, weight: abs(camera.zoomFactor - value) < 0.06 ? .bold : .medium, design: .rounded))
                        .foregroundStyle(abs(camera.zoomFactor - value) < 0.06 ? .yellow : .white)
                        .frame(minWidth: 39, minHeight: 34)
                        .background(abs(camera.zoomFactor - value) < 0.06 ? .white.opacity(0.16) : .black.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var modeSelector: some View {
        HStack(spacing: 21) {
            ForEach(NativeCaptureMode.allCases) { mode in
                Button {
                    camera.setCaptureMode(mode)
                } label: {
                    Text(mode.rawValue)
                        .font(.system(size: 12, weight: camera.captureMode == mode ? .bold : .medium, design: .rounded))
                        .tracking(0.3)
                        .foregroundStyle(camera.captureMode == mode ? .yellow : .white.opacity(0.85))
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .disabled(mode == .portrait && !camera.isPortraitDepthAvailable)
            }
        }
        .padding(.horizontal, 10)
    }

    private var captureControls: some View {
        HStack(alignment: .center) {
            Button {
                showingLibrary = true
            } label: {
                Group {
                    if let image = camera.latestPhoto {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .frame(width: 47, height: 47)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.8), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Open photo library")

            Button {
                if camera.captureMode == .video {
                    camera.toggleVideoRecording()
                } else {
                    camera.capturePhoto()
                }
            } label: {
                ZStack {
                    Circle()
                        .stroke(.white, lineWidth: 4)
                        .frame(width: 76, height: 76)
                    if camera.isRecording {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(.red)
                            .frame(width: 27, height: 27)
                    } else {
                        Circle()
                            .fill(camera.isCapturing ? .white.opacity(0.5) : .white)
                            .frame(width: 62, height: 62)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(!camera.isCameraReady || camera.isCapturing)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(camera.captureMode == .video ? (camera.isRecording ? "Stop recording" : "Start recording") : "Take photo")

            Button {
                camera.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 47, height: 47)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("Switch camera")
        }
    }

    private var bottomTools: some View {
        HStack {
            Button {
                camera.histogramEnabled.toggle()
                camera.persistPreferences()
            } label: {
                Image(systemName: camera.histogramEnabled ? "chart.bar.xaxis" : "chart.bar")
                    .font(.system(size: 17))
                    .foregroundStyle(camera.histogramEnabled ? .yellow : .white.opacity(0.8))
                    .frame(width: 44, height: 32)
            }
            Spacer()
            Text(camera.apertureLabel)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.65))
            Spacer()
            Button {
                showingProControls = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 44, height: 32)
            }
        }
    }
}

private struct CompositionGrid: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let x1 = proxy.size.width / 3
                let x2 = x1 * 2
                let y1 = proxy.size.height / 3
                let y2 = y1 * 2
                path.move(to: CGPoint(x: x1, y: 0))
                path.addLine(to: CGPoint(x: x1, y: proxy.size.height))
                path.move(to: CGPoint(x: x2, y: 0))
                path.addLine(to: CGPoint(x: x2, y: proxy.size.height))
                path.move(to: CGPoint(x: 0, y: y1))
                path.addLine(to: CGPoint(x: proxy.size.width, y: y1))
                path.move(to: CGPoint(x: 0, y: y2))
                path.addLine(to: CGPoint(x: proxy.size.width, y: y2))
            }
            .stroke(.white.opacity(0.55), lineWidth: 0.55)
        }
    }
}

private struct HistogramOverlay: View {
    let values: [Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: 1) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                RoundedRectangle(cornerRadius: 1)
                    .fill(.white.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(1, CGFloat(value) * 290))
            }
        }
        .frame(width: 93, height: 42)
        .padding(6)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Live luminance histogram")
    }
}
