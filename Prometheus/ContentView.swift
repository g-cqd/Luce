import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Root view that switches between the photo picker landing and the editor.
///
/// Supports two import methods:
/// - **Photos library**: via `PhotosPicker` (all platforms)
/// - **File import**: via `.fileImporter` (Finder on macOS, Files on iOS)
///
/// On macOS, Cmd+O opens the file importer.
struct ContentView: View {

    @State private var viewModel = EditorViewModel()
    @State private var showFileImporter = false

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.document.originalImage != nil {
                    EditorView(viewModel: viewModel)
                } else {
                    landingView
                }
            }
            .navigationTitle("Prometheus")
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if viewModel.document.originalImage != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        importMenu
                    }
                }
            }
            .onChange(of: viewModel.selectedPhotoItem) { _, newItem in
                if let item = newItem {
                    Task {
                        await viewModel.loadImage(from: item)
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: Self.supportedImageTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        viewModel.loadImage(from: url)
                    }
                case .failure(let error):
                    viewModel.errorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Landing View

    @ViewBuilder
    private var landingView: some View {
        VStack(spacing: 20) {
            ContentUnavailableView(
                "Open a Photo",
                systemImage: "photo.badge.plus",
                description: Text("Choose a photo from your library or import a file")
            )

            HStack(spacing: 16) {
                PhotosPicker(
                    selection: $viewModel.selectedPhotoItem,
                    matching: .images
                ) {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.bordered)

                Button {
                    showFileImporter = true
                } label: {
                    Label("Open File", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("o", modifiers: .command)
            }
        }
    }

    // MARK: - Import Menu (toolbar when editing)

    private var importMenu: some View {
        Menu {
            PhotosPicker(
                selection: $viewModel.selectedPhotoItem,
                matching: .images
            ) {
                Label("Photo Library", systemImage: "photo.on.rectangle")
            }

            Button {
                showFileImporter = true
            } label: {
                Label("Open File", systemImage: "folder")
            }
        } label: {
            Label("Import", systemImage: "photo.badge.plus")
        }
    }

    // MARK: - Supported Types

    /// Image types supported by the file importer.
    private static let supportedImageTypes: [UTType] = [
        .image, .rawImage, .heic, .heif, .tiff, .bmp, .png, .jpeg,
    ]
}

#Preview {
    ContentView()
}
