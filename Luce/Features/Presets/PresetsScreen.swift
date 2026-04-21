import SwiftUI

/// Presenter-driven replacement for the legacy `PresetLibrarySheet`.
///
/// Binds exclusively to `PresetsPresenter`. The host is responsible for
/// injecting the presenter (wired with a transfer provider + apply handler);
/// the view is pure bindings + intents.
///
/// Layout mirrors the original sheet: a "Save Current Edits" section with
/// a text field + save button, and a "Presets" list with swipe-to-delete.
/// Tapping a preset calls `onApplyPreset` (which the host typically pairs
/// with `dismiss()`).
struct PresetsScreen: View {

    @Bindable var presenter: PresetsPresenter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                saveSection
                presetsSection
            }
            .navigationTitle("Presets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await presenter.onAppear() }
            .alert(
                "Preset",
                isPresented: Binding(
                    get: { presenter.alertMessage != nil },
                    set: { if !$0 { presenter.onAlertDismiss() } }
                )
            ) {
                Button("OK") {}
            } message: {
                if let message = presenter.alertMessage {
                    Text(message)
                }
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var saveSection: some View {
        Section("Save Current Edits") {
            TextField("Preset Name", text: $presenter.draftName)
            Button("Save Preset") {
                Task { await presenter.onSavePreset() }
            }
            .disabled(!presenter.canSave)
        }
    }

    @ViewBuilder
    private var presetsSection: some View {
        Section("Presets") {
            if presenter.presets.isEmpty {
                Text("No presets saved yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(presenter.presets) { preset in
                    PresetRow(preset: preset) {
                        presenter.onApplyPreset(preset)
                        dismiss()
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) {
                            Task { await presenter.onDeletePreset(preset) }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Row

/// A single tappable preset row. Extracted so it can be previewed and
/// re-used independently of the list. All visual chrome (typography,
/// subtitle, trailing affordance) is delegated to the ambient
/// `PresetRowStyle`.
struct PresetRow: View {

    let preset: PhotoEditPreset
    let onTap: () -> Void

    @Environment(\.presetRowStyle) private var style

    var body: some View {
        let configuration = PresetRowStyleConfiguration(
            name: preset.name,
            action: onTap
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
