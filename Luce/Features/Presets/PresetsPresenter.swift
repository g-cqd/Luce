import Foundation
import Observation

/// Owns the UI state for the preset-library sheet: the list of persisted
/// presets, the "save new preset" draft name, and transient alert state.
///
/// Threading: `@MainActor`. Persistence runs on the `PresetServicing`
/// implementation (an actor behind a protocol), so long-running I/O never
/// blocks the main actor; the presenter simply `await`s the returned data.
///
/// The presenter does not know what a "current edit" is — the caller supplies
/// a `transferProvider` closure that produces a `PhotoEditTransfer`
/// snapshot on demand, and an `onApply` closure that routes an applied
/// preset back into the editor. That keeps the presenter free of any
/// `EditorPresenter` / `ImageDocument` dependency.
@MainActor
@Observable
final class PresetsPresenter {

    /// Source of the transfer that `onSavePreset` should persist. Runs on
    /// the main actor, returns `nil` when there is no current document to
    /// snapshot (e.g. empty editor).
    typealias TransferProvider = @MainActor () -> PhotoEditTransfer?

    /// Callback invoked after the user taps a saved preset. The screen is
    /// typically dismissed from this callback by the host.
    typealias ApplyHandler = @MainActor (PhotoEditTransfer) -> Void

    /// Loaded presets. Empty until the first `onAppear`.
    private(set) var presets: [PhotoEditPreset] = []

    /// Text content of the "save new preset" field. Two-way bound.
    var draftName: String = ""

    /// Non-nil when an error alert should be shown.
    var alertMessage: String?

    private let service: PresetServicing
    private let transferProvider: TransferProvider
    private let onApply: ApplyHandler

    init(
        service: PresetServicing,
        transferProvider: @escaping TransferProvider,
        onApply: @escaping ApplyHandler
    ) {
        self.service = service
        self.transferProvider = transferProvider
        self.onApply = onApply
    }

    // MARK: - Intents

    /// User opened the sheet; fetch the persisted preset set.
    func onAppear() async {
        presets = await service.all()
    }

    /// User tapped "Save Preset". Trims the draft, snapshots the current
    /// edit via `transferProvider`, persists, and refreshes the list.
    /// No-op if the trimmed name is empty or no transfer is available.
    func onSavePreset() async {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let transfer = transferProvider() else { return }

        do {
            try await service.save(PhotoEditPreset(name: name, transfer: transfer))
            draftName = ""
            presets = await service.all()
        } catch {
            alertMessage = "Failed to save preset: \(error.localizedDescription)"
        }
    }

    /// User tapped a preset row. Forwards the transfer to the caller via
    /// `onApply`. Does not dismiss — the caller decides.
    func onApplyPreset(_ preset: PhotoEditPreset) {
        onApply(preset.transfer)
    }

    /// User swiped to delete a preset.
    func onDeletePreset(_ preset: PhotoEditPreset) async {
        do {
            try await service.delete(id: preset.id)
            presets = await service.all()
        } catch {
            alertMessage = "Failed to delete preset: \(error.localizedDescription)"
        }
    }

    /// User dismissed the error alert.
    func onAlertDismiss() {
        alertMessage = nil
    }

    // MARK: - Derived

    /// True when the draft name has content after whitespace trimming.
    /// The UI uses this to gate the save button.
    var canSave: Bool {
        !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
