import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Coordinator

/// Observable control surface for the editor's import sources.
///
/// Exposes the two sheet-visibility flags consumed by `EditorImportSourcesModifier`
/// so that action-bar buttons (photos picker / file importer) can present the
/// relevant sheet from anywhere in the view hierarchy without having to hold
/// the raw `@State` themselves.
///
/// Shape mirrors `ChromeController` landed in Phase 4b: the modifier owns the
/// transient pieces (selected picker item, async-load `TaskHolder`); the
/// coordinator owns the outward-facing, observable flags. Note: this currently
/// takes closures rather than an `EditorPresenter` dependency because the
/// consolidated presenter is one phase away (4e / 2f). When the presenter
/// lands, the closures can be replaced by a narrowly-typed `ImportServicing`
/// protocol without changing callers of `.editorImportSources(...)`.
@MainActor
@Observable
final class EditorImportCoordinator {
    /// Whether the PhotosPicker sheet is currently presented.
    var showPhotoPicker: Bool = false

    /// Whether the system file importer is currently presented.
    var showFileImporter: Bool = false

    /// Whether the XMP-sidecar file importer is currently presented.
    /// Pairs with `EditorImportSourcesModifier`'s `.fileImporter` for
    /// `.xml` UTType. Sidecar import applies an `EditSnapshot` parsed
    /// from a Camera Raw / Lightroom-style XMP file via `XMPParser` —
    /// it does not load a photo, so it lives on its own flag.
    var showXMPSidecarImporter: Bool = false

    init(
        showPhotoPicker: Bool = false,
        showFileImporter: Bool = false,
        showXMPSidecarImporter: Bool = false
    ) {
        self.showPhotoPicker = showPhotoPicker
        self.showFileImporter = showFileImporter
        self.showXMPSidecarImporter = showXMPSidecarImporter
    }
}

// MARK: - Task holder

/// Holds a cancellable `Task` without participating in SwiftUI's value comparison,
/// avoiding spurious view updates when the task reference changes.
///
/// Scoped to the import modifier — `ChromeController` now owns its own timer
/// task, so this type only needs to serve the photo-load async bridge.
@MainActor
private final class TaskHolder {
    private var generation: UInt = 0

    private var task: Task<Void, Never>? {
        willSet { task?.cancel() }
    }

    func replace(with operation: @escaping @MainActor () async -> Void) {
        generation &+= 1
        let currentGeneration = generation
        task = Task { [weak self] in
            await operation()
            guard let self, self.generation == currentGeneration else { return }
            self.task = nil
        }
    }

    func cancel() { task = nil }
}

// MARK: - Modifier

/// View modifier that hangs the editor's three import entry points — photos
/// picker, file importer, and drop target — off a single attachment site.
///
/// Behavior is a verbatim port of the original inline attachments previously
/// scattered across `EditorView.body`:
/// - `.photosPicker(isPresented:selection:matching:)` bound to the coordinator.
/// - `.onChange(of: selectedPhotoItem)` bridges the picker selection onto the
///   caller-supplied async loader through a `TaskHolder` so the picker handoff
///   isn't wedged by clearing the selection before the dismiss animation
///   completes.
/// - `.fileImporter(...)` bound to the coordinator.
/// - `.onDrop(of:[.image,.rawImage]...)` matches the first NSItemProvider
///   conforming to any supported UTType and dispatches a loaded URL back on
///   the main actor.
/// - `.onDisappear` cancels the in-flight photo-load task.
struct EditorImportSourcesModifier: ViewModifier {
    @Bindable var coordinator: EditorImportCoordinator
    let onLoadPhotoItem: (PhotosPickerItem) async -> Void
    let onLoadURL: (URL) -> Void
    let onLoadXMPSidecar: (URL) -> Void

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoImportHolder = TaskHolder()

    func body(content: Content) -> some View {
        content
            .photosPicker(
                isPresented: $coordinator.showPhotoPicker,
                selection: $selectedPhotoItem,
                matching: .images
            )
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                photoImportHolder.replace {
                    // Clearing the bound selection while PhotosPicker is still
                    // dismissing can wedge the picker handoff on first import.
                    await onLoadPhotoItem(item)
                    selectedPhotoItem = nil
                }
            }
            .fileImporter(
                isPresented: $coordinator.showFileImporter,
                allowedContentTypes: Self.supportedImageTypes,
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    onLoadURL(url)
                }
            }
            .fileImporter(
                isPresented: $coordinator.showXMPSidecarImporter,
                allowedContentTypes: Self.supportedSidecarTypes,
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    onLoadXMPSidecar(url)
                }
            }
            .onDrop(of: [.image, .rawImage], isTargeted: nil, perform: handleDrop)
            .onDisappear {
                photoImportHolder.cancel()
            }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        let imageTypes: [UTType] = Self.supportedImageTypes
        guard
            let matchedType = imageTypes.first(where: {
                provider.hasItemConformingToTypeIdentifier($0.identifier)
            })
        else {
            return false
        }

        provider.loadFileRepresentation(forTypeIdentifier: matchedType.identifier) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                onLoadURL(url)
            }
        }
        return true
    }

    static let supportedImageTypes: [UTType] = [
        .image, .rawImage, .heic, .heif, .tiff, .bmp, .png, .jpeg,
    ]

    /// XMP sidecars are plain XML files (Camera Raw / Lightroom-style).
    ///
    /// Accepting `.xml` is the broad match; UTI-tagged `.xmp` would be
    /// preferable but `UTType("com.adobe.xmp")` is not registered in the
    /// app's `LSItemContentTypes`. Plain `.xml` catches both XMP and
    /// arbitrary XML — `XMPParser` rejects unparseable input gracefully.
    static let supportedSidecarTypes: [UTType] = [.xml]
}

// MARK: - Public extension

extension View {
    /// Attach the editor's import sources (photos picker, file importer, drop
    /// target) to this view using a shared `EditorImportCoordinator`.
    ///
    /// - Parameters:
    ///   - coordinator: Observable holder for the two sheet-visibility flags.
    ///     Flip `showPhotoPicker` / `showFileImporter` to present the
    ///     corresponding source.
    ///   - onLoadPhotoItem: Async loader invoked with the selected
    ///     `PhotosPickerItem`. Called via an internal `TaskHolder` so the
    ///     picker's dismiss animation completes cleanly.
    ///   - onLoadURL: Synchronous loader invoked on the main actor with a URL
    ///     from the file importer or a drag-and-drop source.
    ///   - onLoadXMPSidecar: Loader invoked when a `.xmp` sidecar file is selected.
    /// - Returns: A view with the modifier applied.
    func editorImportSources(
        coordinator: EditorImportCoordinator,
        onLoadPhotoItem: @escaping (PhotosPickerItem) async -> Void,
        onLoadURL: @escaping (URL) -> Void,
        onLoadXMPSidecar: @escaping (URL) -> Void
    ) -> some View {
        modifier(
            EditorImportSourcesModifier(
                coordinator: coordinator,
                onLoadPhotoItem: onLoadPhotoItem,
                onLoadURL: onLoadURL,
                onLoadXMPSidecar: onLoadXMPSidecar
            )
        )
    }
}
