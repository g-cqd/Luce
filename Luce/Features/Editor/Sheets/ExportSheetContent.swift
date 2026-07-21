import Dependence
import SwiftUI

/// Hosts the `ExportPresenter` for the lifetime of a single sheet
/// presentation. The presenter is constructed once in `init` and
/// stored in `@State`, so it survives body recomputations but resets
/// on each re-presentation. An `onChange` bridge keeps the presenter's
/// `previewImage` in sync with `processedImage` — the presenter itself
/// has no dependency on `EditorPresenter`.
struct ExportSheetContent: View {
    @Bindable var presenter: EditorPresenter
    @State private var exportPresenter: ExportPresenter

    init(presenter: EditorPresenter) {
        self.presenter = presenter
        self._exportPresenter = State(
            wrappedValue: Self.makePresenter(presenter: presenter)
        )
    }

    var body: some View {
        ExportScreen(presenter: exportPresenter)
            .onAppear {
                exportPresenter.previewImage = presenter.processedImage
            }
            .onChange(of: presenter.processedImage) { _, newValue in
                exportPresenter.previewImage = newValue
            }
    }

    private static func makePresenter(presenter: EditorPresenter) -> ExportPresenter {
        @Dependency(\.appSettings) var appSettings
        // `ExportPresenter` resolves `\.exportService` from the ambient
        // container — a single `ExportService` whose pipeline reuses
        // the app's `\.metalContext`.
        return ExportPresenter(
            settings: presenter.exportSettings,
            capabilities: ExportCapabilities(
                hasRAWSource: presenter.document.capabilities.hasRAWSource
            ),
            requestProvider: { [weak presenter] currentSettings in
                guard let presenter,
                    let originalImage = presenter.document.originalImage
                else { return nil }
                // Mirror the live preview's snapshot post-processing so the
                // exported file matches what the canvas showed (WYSIWYG).
                // `EditorSession.enqueueCurrentSnapshot` injects the app-wide
                // HSL strategy and honors the HDR preference; the raw
                // `photoEdit.snapshot` is hard-pinned to `.colorCube` and
                // carries the per-photo `hdrEnabled` unfiltered, so replicate
                // both here — and on **every** layer, since each layer runs its
                // own chain and these are global render settings (design §4).
                let edit = presenter.document.photoEdit
                var snapshot = edit.snapshot
                snapshot.hslImplementation = appSettings.hslImplementation
                if appSettings.disableHDRRendering {
                    snapshot.hdrEnabled = false
                }
                // The whole generic stack, with the same global render overrides
                // applied per layer. `layers[0].snapshot` stays equal to
                // `snapshot`, so a lone base layer exports byte-identically to the
                // flat path; a 2+ layer stack composites through the same executor.
                var layers = edit.migratedBaseStack()
                for index in layers.indices {
                    layers[index].snapshot.hslImplementation = appSettings.hslImplementation
                    if appSettings.disableHDRRendering {
                        layers[index].snapshot.hdrEnabled = false
                    }
                }
                return ExportRequest(
                    image: originalImage,
                    rawData: presenter.document.rawData,
                    snapshot: snapshot,
                    metadata: presenter.document.sourceMetadata,
                    settings: currentSettings,
                    baseName: presenter.exportBaseName,
                    depthData: presenter.session.currentDepthData,
                    nativeRAWSource: presenter.document.nativeRAWSource,
                    rawDevelopSettings: presenter.document.rawSettings,
                    requiresNativeRAWEngine: appSettings.forceNativeRAWEngine,
                    layers: layers
                )
            },
            persistSettings: { [weak presenter] settings in
                Task { @MainActor in
                    presenter?.exportSettings = settings
                    settings.saveToDefaults()
                }
            }
        )
    }
}
