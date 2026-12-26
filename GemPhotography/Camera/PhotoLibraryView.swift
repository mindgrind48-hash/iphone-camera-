import Photos
import SwiftUI
import UIKit

struct PhotoAssetSelection: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

final class PhotoLibraryModel: ObservableObject {
    @Published private(set) var assets: [PHAsset] = []
    @Published private(set) var message = "Loading Photos…"
    @Published private(set) var isLoading = true

    private let imageManager = PHCachingImageManager()

    func load() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
                DispatchQueue.main.async {
                    self?.loadAssets(for: status)
                }
            }
        } else {
            loadAssets(for: current)
        }
    }

    private func loadAssets(for status: PHAuthorizationStatus) {
        guard status == .authorized || status == .limited else {
            isLoading = false
            message = "Photo library access was not granted. You can still capture and save new photographs."
            return
        }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var fetched: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in
            fetched.append(asset)
        }
        assets = fetched
        isLoading = false
        message = fetched.isEmpty ? "No photographs found in your library." : ""
    }

    func requestImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFill,
        completion: @escaping (UIImage?) -> Void
    ) {
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: contentMode,
            options: options
        ) { image, _ in
            guard let image else { return }
            DispatchQueue.main.async { completion(image) }
        }
    }
}

struct PhotoLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = PhotoLibraryModel()
    @State private var selectedAsset: PhotoAssetSelection?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 2),
        count: 3
    )

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoading {
                    ProgressView("Loading Photos…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.assets.isEmpty {
                    ContentUnavailableView(
                        "Photo Library",
                        systemImage: "photo.on.rectangle.angled",
                        description: Text(model.message)
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(model.assets, id: \.localIdentifier) { asset in
                                Button {
                                    selectedAsset = PhotoAssetSelection(asset: asset)
                                } label: {
                                    PhotoAssetThumbnail(asset: asset, model: model)
                                        .aspectRatio(1, contentMode: .fill)
                                        .clipped()
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Open photograph")
                            }
                        }
                    }
                }
            }
            .background(Color.black)
            .navigationTitle("Photo Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { model.load() }
        .sheet(item: $selectedAsset) { selection in
            PhotoAssetDetailView(asset: selection.asset, model: model)
        }
        .preferredColorScheme(.dark)
    }
}

private struct PhotoAssetThumbnail: View {
    let asset: PHAsset
    let model: PhotoLibraryModel
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .overlay(ProgressView().tint(.white.opacity(0.8)))
            }
        }
        .onAppear {
            model.requestImage(for: asset, targetSize: CGSize(width: 360, height: 360)) {
                image = $0
            }
        }
    }
}

private struct PhotoAssetDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let asset: PHAsset
    let model: PhotoLibraryModel
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView("Loading photograph…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                VStack(spacing: 4) {
                    Text("\(asset.pixelWidth) × \(asset.pixelHeight)")
                        .font(.system(.footnote, design: .monospaced))
                    if let date = asset.creationDate {
                        Text(date.formatted(date: .long, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if asset.mediaSubtypes.contains(.photoLive) {
                        Label("Live Photo", systemImage: "livephoto")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 8)
            }
            .padding()
            .navigationTitle("Photograph")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            model.requestImage(
                for: asset,
                targetSize: CGSize(width: 2400, height: 2400),
                contentMode: .aspectFit
            ) { image = $0 }
        }
        .preferredColorScheme(.dark)
    }
}
