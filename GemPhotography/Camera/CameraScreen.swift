import AVFoundation
import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraManager()
    @State private var showManualControls = false
    @State private var zoomAtGestureStart: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()

                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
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
                            .onEnded { _ in
                                zoomAtGestureStart = camera.zoomFactor
                            }
                    )

                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    if !camera.availableLenses.isEmpty && !camera.isFrontCamera {
                        lensSelector
                            .padding(.bottom, 22)
                    }
                    captureBar
                    statusBar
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
    }

    private var topBar: some View {
        HStack {
            Button {
                camera.toggleFlash()
            } label: {
                Image(systemName: camera.flashEnabled ? "bolt.fill" : "bolt.slash")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Toggle flash")

            Spacer()

            VStack(spacing: 2) {
                Text("GEM PHOTOGRAPHY")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(1.6)
                Text(camera.isFrontCamera ? "FRONT CAMERA" : "PHOTO")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .foregroundStyle(.white)

            Spacer()

            Button {
                showManualControls = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Manual camera controls")
        }
        .padding(.top, 10)
    }

    private var lensSelector: some View {
        HStack(spacing: 12) {
            ForEach(camera.availableLenses) { lens in
                Button {
                    camera.selectLens(id: lens.id)
                } label: {
                    Text(lens.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(camera.selectedLensID == lens.id ? .black : .white)
                        .frame(width: 48, height: 38)
                        .background(
                            camera.selectedLensID == lens.id ? Color.white : Color.black.opacity(0.38),
                            in: Capsule()
                        )
                }
                .accessibilityLabel("Select (lens.title) lens")
            }
        }
        .padding(7)
        .background(.black.opacity(0.22), in: Capsule())
    }

    private var captureBar: some View {
        HStack(alignment: .center) {
            Group {
                if let latestPhoto = camera.latestPhoto {
                    Image(uiImage: latestPhoto)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.55), lineWidth: 1))
            .frame(maxWidth: .infinity)

            Button {
                camera.capturePhoto()
            } label: {
                ZStack {
                    Circle()
                        .stroke(.white, lineWidth: 4)
                        .frame(width: 76, height: 76)
                    Circle()
                        .fill(.white)
                        .frame(width: 62, height: 62)
                    if camera.isCapturing {
                        ProgressView()
                            .tint(.black)
                    }
                }
            }
            .disabled(!camera.isCameraReady || camera.isCapturing)
            .accessibilityLabel("Take photograph")
            .frame(maxWidth: .infinity)

            Button {
                camera.switchCamera()
            } label: {
                Image(systemName: "camera.rotate")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Switch front and rear camera")
            .frame(maxWidth: .infinity)
        }
        .padding(.bottom, 8)
    }

    private var statusBar: some View {
        Text(camera.statusMessage)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.82))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(.black.opacity(0.28), in: Capsule())
    }
}
