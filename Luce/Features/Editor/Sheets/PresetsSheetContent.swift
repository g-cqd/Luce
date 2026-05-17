import SwiftUI

/// Hosts the `PresetsPresenter` for the lifetime of a single sheet.
///
/// presentation. The presenter wraps a `PresetService` (live disk-backed
/// store) and forwards applied presets back into the editor presenter via
/// `applyPreset`. Save snapshots the current `photoEdit` at the moment
/// of tap.
struct PresetsSheetContent: View {
    @Bindable var presenter: EditorPresenter
    @State private var presetsPresenter: PresetsPresenter
    /// Threaded from `Modal.presets(focus:)` so a deep link can land on a
    /// specific row. `nil` for the plain "Open Presets" entry point.
    private let initialFocus: PhotoEditPreset.ID?

    init(presenter: EditorPresenter, initialFocus: PhotoEditPreset.ID? = nil) {
        self.presenter = presenter
        self.initialFocus = initialFocus
        self._presetsPresenter = State(
            wrappedValue: Self.makePresenter(presenter: presenter)
        )
    }

    var body: some View {
        PresetsScreen(
            presenter: presetsPresenter,
            showRAWSection: presenter.document.hasRAWData || presenter.document.isProRAW,
            initialFocus: initialFocus
        )
    }

    private static func makePresenter(presenter: EditorPresenter) -> PresetsPresenter {
        // No `service:` — `PresetsPresenter` resolves `\.presetService`
        // from the ambient dependency container. `LuceApp.init` registers
        // a single live `PresetService` so the editor, this sheet, and
        // App Intents all share one on-disk preset store.
        PresetsPresenter(
            transferProvider: { [weak presenter] in
                guard let presenter else { return nil }
                return PhotoEditTransfer(edit: presenter.document.photoEdit)
            },
            baselineProvider: { [weak presenter] in
                presenter?.document.baselineSnapshot
            },
            onApply: { [weak presenter] preset in
                presenter?.applyPreset(preset)
            }
        )
    }
}
