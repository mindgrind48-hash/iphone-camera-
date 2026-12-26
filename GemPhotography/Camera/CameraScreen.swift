import AVFoundation
import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraManager()
    @State private var showManualControls = false
    @State private var showPhotoLibrary = false
    @State private var zoomAtGestureStart: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture().onEnded { value in
                            let point = CGPoint(
                                x: min(max(value.location.x / geometry.size.width, 0), 1),
                                y: min(max(value.location.y / geometry.size.height, 0), 1)
                            )
                            camera.focus(at: point)
                        }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in
                                camera.setZoom(zoomAtGestureStart * value.magnification)
                            }
                            .onEnded { _ in zoomAtGestureStart = camera.zoomFactor }
                    )

                VStack(spacing: 0) {
                    topBar
                    histogramPanel
                    Spacer(minLength: 12)
                    formatSelector
                    if !camera.availableLenses.isEmpty && !camera.isFrontCamera {
                        lensSelector.padding(.top, 12)
                    }
                    captureBar.padding(.top, 18)
                    statusBar.padding(.top, 10)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, max(geometry.safeAreaInsets.bottom == 0 ? 18 : 8, 8))
            }
            .ignoresSafeArea()
        }
        .task { camera.start() }
        .onDisappear { camera.stop() }
        .sheet(isPresented: $showManualControls) {
            ManualControlsView(camera: camera)
                .presentationDetents([.medium, .large])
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
    }

    private var topBar: some View {
        HStack {
            Button { camera.toggleFlash() } label: {
                Image(systemName: camera.flashEnabled ? "bolt.fill" : "bolt.slash")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.38), in: Circle())
            }
            .disabled(!camera.isFlashAvailable)
            .accessibilityLabel("Toggle flash")

            Spacer()
            VStack(spacing: 2) {
                Text("GEM PHOTOGRAPHY")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(1.6)
                Text(camera.captureMode.rawValue.uppercased())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .foregroundStyle(.white)
            Spacer()

            Button { showManualControls = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.38), in: Circle())
            }
            .accessibilityLabel("Photography controls")
        }
        .padding(.top, 10)
    }

    private var histogramPanel: some View {
        HStack(spacing: 10) {
            Text("LIVE")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
            HistogramView(values: camera.histogram)
                .frame(height: 34)
            if camera.highlightPercent > 1.0 {
                Text("CLIP \(Int(camera.highlightPercent))%")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.yellow)
            } else {
                Text("HIST")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 12))
        .opacity(camera.histogramEnabled ? 1 : 0)
        .padding(.top, 8)
    }

    private var formatSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(camera.availableCaptureModes) { mode in
                    Button { camera.setCaptureMode(mode) } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(camera.captureMode == mode ? .black : .white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                camera.captureMode == mode ? Color.white : Color.black.opacity(0.42),
                                in: Capsule()
                            )
                    }
                    .accessibilityLabel("Capture format \(mode.rawValue)")
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var lensSelector: some View {
        HStack(spacing: 12) {
            ForEach(camera.availableLenses) { lens in
                Button { camera.selectLens(id: lens.id) } label: {
                    Text(lens.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(camera.selectedLensID == lens.id ? .black : .white)
                        .frame(width: 48, height: 38)
                        .background(
                            camera.selectedLensID == lens.id ? Color.white : Color.black.opacity(0.38),
                            in: Capsule()
                        )
                }
                .accessibilityLabel("Select \(lens.title) lens")
            }
        }
        .padding(7)
        .background(.black.opacity(0.22), in: Capsule())
    }

    private var captureBar: some View {
        HStack(alignment: .center) {
            Button {
                showPhotoLibrary = true
            } label: {
                Group {
                    if let latestPhoto = camera.latestPhoto {
                        Image(uiImage: latestPhoto).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 19))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open photo library")
            .frame(maxWidth: .infinity)

            Button { camera.capturePhoto() } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                    Circle().fill(.white).frame(width: 62, height: 62)
                    if camera.isCapturing {
                        ProgressView().tint(.black)
                    }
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
                    .background(.black.opacity(0.35), in: Circle())
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.bottom, 4)
    }

    private var statusBar: some View {
        Text(camera.statusMessage)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.86))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(.black.opacity(0.35), in: Capsule())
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
