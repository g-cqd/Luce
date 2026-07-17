import SwiftUI

/// Preset library sheet. A "Save Current Edits" section with a text
/// field + save button, and a "Presets" list with swipe-to-delete.
/// Tapping a preset calls `onApplyPreset` (typically paired with
/// `dismiss()` by the host).
struct PresetsScreen: View {
    @Bindable var presenter: PresetsPresenter
    @State private var showingSaveOptions = false
    /// Preset queued for destructive confirmation. Mirrors
    /// `OverflowMenuGroup`'s reset-edits dialog so both destructive
    /// flows behave the same way.
    @State private var pendingDelete: PhotoEditPreset?
    private let showRAWSection: Bool
    /// Threaded from `Modal.presets(focus:)` so a deep link can land
    /// the user on a specific row.
    private let initialFocus: PhotoEditPreset.ID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.haptics) private var haptics

    init(
        presenter: PresetsPresenter,
        showRAWSection: Bool = false,
        initialFocus: PhotoEditPreset.ID? = nil
    ) {
        self.presenter = presenter
        self.showRAWSection = showRAWSection
        self.initialFocus = initialFocus
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    saveSection
                    presetsSection
                }
                .onChange(of: presenter.presets.map(\.id)) { _, _ in
                    scrollToInitialFocus(using: proxy)
                }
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
            .sheet(isPresented: $showingSaveOptions) {
                SavePresetOptionsScreen(
                    presenter: presenter,
                    showRAWSection: showRAWSection,
                    onDismiss: { showingSaveOptions = false }
                )
            }
            .confirmationDialog(
                pendingDelete.map { "Delete \"\($0.name)\"?" } ?? "Delete preset?",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { preset in
                Button("Delete", role: .destructive) {
                    haptics.warning()
                    Task { await presenter.onDeletePreset(preset) }
                }
            } message: { _ in
                Text("This cannot be undone.")
            }
        }
    }

    /// Scroll the list to `initialFocus` once `presenter.presets`
    /// materialises from disk. A missing id is a silent no-op so a
    /// stale deep link doesn't surprise the user.
    private func scrollToInitialFocus(using proxy: ScrollViewProxy) {
        guard let focus = initialFocus,
            presenter.presets.contains(where: { $0.id == focus })
        else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(focus, anchor: .center)
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var saveSection: some View {
        Section("Save Current Edits") {
            TextField("Preset Name", text: $presenter.draftName)
            Button("Save Preset…") {
                showingSaveOptions = true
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
                    .id(preset.id)
                    .swipeActions {
                        Button("Delete", role: .destructive) {
                            pendingDelete = preset
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Row

/// A single tappable preset row. Extracted so it can be previewed and
/// re-used independently of the list; visual chrome is delegated to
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
