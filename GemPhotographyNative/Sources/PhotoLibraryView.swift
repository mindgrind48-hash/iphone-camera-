import PhotosUI
import SwiftUI

struct NativePhotoLibraryView: View {
    let latestPhoto: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var selectionMessage = "Select a photo from your library."

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Group {
                    if let selectedImage {
                        Image(uiImage: selectedImage)
                            .resizable()
                            .scaledToFit()
                    } else if let latestPhoto {
                        Image(uiImage: latestPhoto)
                            .resizable()
                            .scaledToFit()
                    } else {
                        ContentUnavailableView(
                            "No recent photo",
                            systemImage: "photo",
                            description: Text("Choose an image from your Photos library.")
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                PhotosPicker(selection: $selectedItem, matching: .images) {
                    Label("Choose from Photos", systemImage: "photo.on.rectangle")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                .padding(.horizontal, 22)

                Text(selectionMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 10)
            }
            .navigationTitle("Recent Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: selectedItem) {
                guard let selectedItem else { return }
                do {
                    if let data = try await selectedItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        selectedImage = image
                        selectionMessage = "Selected image"
                    }
                } catch {
                    selectionMessage = "Could not load the selected image."
                }
            }
        }
    }
}
