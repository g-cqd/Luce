import Dependence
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
    /// Source of the transfer that `onSavePreset` should persist.
    ///
    /// Runs on
    /// the main actor, returns `nil` when there is no current document to
    /// snapshot (e.g. empty editor).
    typealias TransferProvider = @MainActor () -> PhotoEditTransfer?

    /// Source of the current document's baseline snapshot at save time.
    ///
    /// Only consulted when `saveMode == .diff`. Returning `nil` degrades
    /// a diff save into an absolute save — the same preset will still
    /// apply correctly, just without the delta-rebasing benefit.
    typealias BaselineProvider = @MainActor () -> EditSnapshot?

    /// Callback invoked after the user taps a saved preset.
    ///
    /// Receives the
    /// full preset (mode, includedMask, baselineSnapshot) so the caller
    /// can apply it correctly. The screen is typically dismissed from
    /// this callback by the host.
    typealias ApplyHandler = @MainActor (PhotoEditPreset) -> Void

    /// Loaded presets.
    ///
    /// Empty until the first `onAppear`.
    private(set) var presets: [PhotoEditPreset] = []

    /// Text content of the "save new preset" field.
    ///
    /// Two-way bound.
    var draftName: String = ""

    /// Non-nil when an error alert should be shown.
    var alertMessage: String?

    /// Save-mode selection for the preset currently being saved.
    ///
    /// Reset
    /// to `.absolute` after each successful save.
    var saveMode: PresetMode = .absolute

    /// Which parameters the user has chosen to include in the preset.
    ///
    /// they're about to save. Reset to `.all` after each successful save.
    var includedMask: EditSnapshot.ParameterMask = .all

    private let service: PresetServicing
    private let transferProvider: TransferProvider
    private let baselineProvider: BaselineProvider
    private let onApply: ApplyHandler

    /// `service` is optional so production call sites (the sheet host).
    ///
    /// can rely on the ambient `\.presetService` dependency. Tests still
    /// pass a fake explicitly to keep their assertions self-contained
    /// without a `withDependencies` block.
    init(
        service: (any PresetServicing)? = nil,
        transferProvider: @escaping TransferProvider,
        baselineProvider: @escaping BaselineProvider = { nil },
        onApply: @escaping ApplyHandler
    ) {
        if let service {
            self.service = service
        } else {
            @Dependency(\.presetService) var resolved
            self.service = resolved
        }
        self.transferProvider = transferProvider
        self.baselineProvider = baselineProvider
        self.onApply = onApply
    }

    // MARK: - Intents

    /// User opened the sheet; fetch the persisted preset set.
    func onAppear() async {
        presets = await service.all()
    }

    /// User confirmed "Save Preset" from the options screen.
    ///
    /// Trims the
    /// draft, snapshots the current edit via `transferProvider`, captures
    /// the source baseline when diff mode is selected, persists, and
    /// refreshes the list. No-op if the trimmed name is empty or no
    /// transfer is available.
    func onSavePreset() async {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let transfer = transferProvider() else { return }

        let baseline: EditSnapshot? = saveMode == .diff ? baselineProvider() : nil
        // Nil includedMask means "everything" to the apply path. Storing
        // `.all` explicitly is equivalent but wastes bytes, so collapse.
        let storedMask: EditSnapshot.ParameterMask? = includedMask == .all ? nil : includedMask

        let preset = PhotoEditPreset(
            name: name,
            transfer: transfer,
            mode: saveMode,
            baselineSnapshot: baseline,
            includedMask: storedMask
        )

        do {
            try await service.save(preset)
            draftName = ""
            saveMode = .absolute
            includedMask = .all
            presets = await service.all()
        } catch {
            alertMessage = "Failed to save preset: \(error.localizedDescription)"
        }
    }

    /// User tapped a preset row.
    ///
    /// Forwards the full preset to the caller
    /// via `onApply`. Does not dismiss — the caller decides.
    func onApplyPreset(_ preset: PhotoEditPreset) {
        onApply(preset)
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
    ///
    /// The UI uses this to gate the save button.
    var canSave: Bool {
        !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
