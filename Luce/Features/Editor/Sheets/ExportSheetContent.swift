import SwiftUI

/// Hosts the `ExportPresenter` for the lifetime of a single sheet
/// presentation.
///
/// The presenter is constructed once in `init` and stored in `@State`, so it
/// survives the parent's body recomputations but resets every time the sheet
/// is re-presented. The presenter's `previewImage` is kept in sync with
/// `presenter.processedImage` by a small `onChange` bridge — the presenter
/// itself has no dependency on `EditorPresenter`.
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
        ExportPresenter(
            settings: presenter.exportSettings,
            capabilities: ExportCapabilities(
                hasRAWSource: presenter.document.capabilities.hasRAWSource
            ),
            service: ExportService(pipeline: presenter.pipeline),
            requestProvider: { [weak presenter] currentSettings in
                guard let presenter,
                      let originalImage = presenter.document.originalImage
                else { return nil }
                return ExportRequest(
                    image: originalImage,
                    rawData: presenter.document.rawData,
                    snapshot: presenter.document.photoEdit.snapshot,
                    metadata: presenter.document.sourceMetadata,
                    settings: currentSettings,
                    baseName: presenter.exportBaseName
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
