import SwiftUI

/// Standalone entry point for the "Save Preset" sub-flow. Mounted by
/// `EditorScreen.sheet(item:)` when the router presents `.savePreset`
/// — i.e. when a `luce://editor/presets/save` deep link or an
/// `OpenSavePresetIntent` lands without going through the presets
/// list. Reuses `PresetsPresenter` so the save persists into the same
/// on-disk store as `PresetsScreen`.
///
/// Layout collapses the equivalent of `PresetsScreen.saveSection +
/// SavePresetOptionsScreen` into a single sheet for this entry point.
struct SavePresetSheetContent: View {
    @Bindable var presenter: EditorPresenter
    @State private var presetsPresenter: PresetsPresenter
    @Environment(\.dismiss) private var dismiss

    init(presenter: EditorPresenter) {
        self.presenter = presenter
        self._presetsPresenter = State(
            wrappedValue: Self.makePresenter(presenter: presenter)
        )
    }

    var body: some View {
        let showRAWSection = presenter.document.hasRAWData || presenter.document.isProRAW
        return NavigationStack {
            Form {
                Section("Name") {
                    TextField("Preset Name", text: $presetsPresenter.draftName)
                        .submitLabel(.done)
                }
                PresetSaveModeSelector(mode: $presetsPresenter.saveMode)
                ForEach(FieldCatalog.sections(showRAWSection: showRAWSection)) { group in
                    Section {
                        PresetFieldGroup(
                            title: group.title,
                            mask: $presetsPresenter.includedMask,
                            entries: group.entries
                        )
                    }
                }
            }
            .navigationTitle("Save Preset")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await presetsPresenter.onSavePreset()
                            dismiss()
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private var canSave: Bool {
        presetsPresenter.canSave
            && !presetsPresenter.includedMask.isDisjoint(with: .all)
    }

    /// Same wiring as `PresetsSheetContent.makePresenter`. `onApply`
    /// is unreachable from this entry point (no apply UI) but is
    /// required by the init — supplied as a no-op.
    private static func makePresenter(presenter: EditorPresenter) -> PresetsPresenter {
        PresetsPresenter(
            transferProvider: { [weak presenter] in
                guard let presenter else { return nil }
                return PhotoEditTransfer(edit: presenter.document.photoEdit)
            },
            baselineProvider: { [weak presenter] in
                presenter?.document.baselineSnapshot
            },
            onApply: { _ in }
        )
    }
}
