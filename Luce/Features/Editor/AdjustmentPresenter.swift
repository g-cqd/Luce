import SwiftUI

/// Owns the adjustment-binding surface consumed by `AdjustmentPanel`.
///
/// Wraps `EditorSession` (pipeline writes + RAW redecode) and
/// `UndoController` (history commit debounce) so the panel never
/// touches either directly.
///
/// The presenter exposes two kinds of API:
///  1. Intent methods (`updateRenderedParameter`, `updateRAWParameter`,
///     `updateRAWTemperatureEnabled`, `updateProRAWEnabled`,
///     `setRawAdjustmentEditing`) that apply a parameter change and
///     schedule the correct pipeline / history / RAW-redecode side
///     effects.
///  2. `Binding` factories (`renderedFloat`, `renderedBool`,
///     `rawFloat`, `rawBool`, `proRAWEnabled`, `rawTemperatureEnabled`)
///     that wire those intents directly into SwiftUI controls.
///
/// `commitCurrentSnapshotToHistory()` is exposed so the owning
/// orchestrator (today `EditorPresenter`, tomorrow `EditorPresenter`)
/// can force a commit after reset / applyTransfer / photo switch.
///
/// Threading: `@MainActor`. The presenter holds `session` and
/// `undoController` by reference; both are `@MainActor` so no actor
/// hops are needed from a view body.
@MainActor
@Observable
final class AdjustmentPresenter {
    // MARK: - Dependencies

    private let session: EditorSession
    private let undoController: UndoController

    // MARK: - Read-through (for view conditionals / binding getters)

    /// The live document.
    ///
    /// Exposed so the panel can gate sections on
    /// `document.capabilities` and read `document.parameters` in
    /// conditional content (e.g. `if halationEnabled { … }`).
    var document: ImageDocument { session.document }

    /// Per-photo baseline snapshot. `ValueSlider` "reset to default"
    /// snaps to these values rather than the global
    /// `EditParameters.default*` constants so reset preserves the
    /// photo's load-time appearance.
    var baseline: EditSnapshot { session.document.baselineSnapshot }

    // MARK: - Init

    init(session: EditorSession, undoController: UndoController) {
        self.session = session
        self.undoController = undoController
    }

    // MARK: - Intent surface

    /// Apply a rendered (non-RAW) `Float` parameter change.
    ///
    /// Schedules a
    /// 33 ms snapshot enqueue and a 100 ms history-commit debounce.
    /// Switching to a different keypath flushes the pending commit so
    /// the prior slider's final value isn't coalesced with the new one.
    func updateRenderedParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>,
        to value: Float
    ) {
        if let pending = undoController.pendingKeyPath, pending != keyPath {
            undoController.cancelScheduledCommit()
            commitCurrentSnapshotToHistory()
        }
        undoController.pendingKeyPath = keyPath
        session.document.parameters[keyPath: keyPath] = value
        session.scheduleSnapshotEnqueue()
        scheduleHistoryCommit()
    }

    /// Apply a rendered `Bool` parameter change.
    ///
    /// Toggles commit
    /// immediately — there's no scrubbing to coalesce.
    func updateRenderedParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>,
        to value: Bool
    ) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        session.document.parameters[keyPath: keyPath] = value
        session.scheduleSnapshotEnqueue()
        commitCurrentSnapshotToHistory()
    }

    /// Apply a RAW `Float` parameter change.
    ///
    /// Routes through
    /// `scheduleCurrentRAWRedecode` which either re-decodes the RAW
    /// (draft while scrubbing, non-draft on release) or falls through
    /// to the standard enqueue path for non-RAW documents.
    func updateRAWParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>,
        to value: Float
    ) {
        session.document.parameters[keyPath: keyPath] = value
        scheduleCurrentRAWRedecode()
    }

    func updateRAWParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>,
        to value: Bool
    ) {
        session.document.parameters[keyPath: keyPath] = value
        scheduleCurrentRAWRedecode()
    }

    /// Toggles the custom-white-balance RAW surface.
    ///
    /// When enabling,
    /// seeds temperature/tint from the decoder's neutral reference so
    /// the UI starts from a visually-neutral state.
    func updateRAWTemperatureEnabled(_ isEnabled: Bool) {
        guard session.document.hasRAWData else { return }
        session.document.parameters.rawTemperatureEnabled = isEnabled
        if isEnabled {
            session.document.parameters.rawTemperature =
                session.document.rawNeutralTemperature
                ?? session.document.parameters.sourceTemperature
            session.document.parameters.rawTint = session.document.rawNeutralTint ?? 0
        }
        scheduleCurrentRAWRedecode()
    }

    /// Toggles ProRAW processing.
    ///
    /// Forces a full RAW reload and
    /// immediately commits the snapshot — ProRAW toggling is an
    /// unambiguous user intent, not a scrub.
    func updateProRAWEnabled(_ isEnabled: Bool) {
        guard session.document.parameters.proRAWEnabled != isEnabled else { return }
        session.document.parameters.proRAWEnabled = isEnabled
        session.isProcessing = true
        session.document.reloadRAW(proRAWEnabled: isEnabled)
        session.startProcessingPipeline()
        commitCurrentSnapshotToHistory()
    }

    /// Slider begin/end callback for RAW adjustments — flips the
    /// session's RAW-editing flag so scrub redecodes stay draft and
    /// release commits a non-draft.
    func setRawAdjustmentEditing(_ isEditing: Bool) {
        session.setRawAdjustmentEditing(isEditing)
    }

    /// Slider begin/end callback for rendered-parameter adjustments.
    ///
    /// Flips the session's `isScrubbing` flag — no additional side
    /// effects (the rendered-param path already coalesces through
    /// `scheduleSnapshotEnqueue`). Wired to every rendered
    /// `ValueSlider` call site via `onEditingChanged`.
    func setRenderedAdjustmentEditing(_ isEditing: Bool) {
        session.setRenderedAdjustmentEditing(isEditing)
    }

    /// Direct snapshot enqueue, bypassing the typed intent methods.
    ///
    /// Used by the `rendered(_:)` generic binding which writes values
    /// whose side effects don't include history commit (e.g. enum
    /// picker selections that the user can always reverse by picking
    /// again).
    func enqueueCurrentSnapshot() {
        session.enqueueCurrentSnapshot()
    }

    // MARK: - History commit (also used by reset / transfer paths)

    /// Force a history commit for the current snapshot.
    ///
    /// Safe to call
    /// repeatedly — `UndoController.commit(current:onCommit:)` dedupes
    /// against the HEAD snapshot.
    func commitCurrentSnapshotToHistory() {
        undoController.commit(current: session.document.photoEdit.snapshot) { [weak self] _, _ in
            self?.session.updateEditedBadge()
            self?.session.schedulePersistence()
        }
    }

    // MARK: - Private scheduling

    private func scheduleHistoryCommit(delayMilliseconds: Int = 100) {
        undoController.scheduleCommit(delayMilliseconds: delayMilliseconds) { [weak self] in
            self?.commitCurrentSnapshotToHistory()
        }
    }

    private func scheduleCurrentRAWRedecode() {
        let hadRAW = session.document.hasRAWData
        session.scheduleCurrentRAWRedecode { [weak self] in
            self?.commitCurrentSnapshotToHistory()
        }
        if !hadRAW {
            scheduleHistoryCommit()
        }
    }

    // MARK: - Binding factories

    func renderedFloat(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>
    ) -> Binding<Float> {
        Binding(
            get: { self.session.document.parameters[keyPath: keyPath] },
            set: { self.updateRenderedParameter(keyPath, to: $0) }
        )
    }

    /// Generic rendered-parameter binding for non-Float / non-Bool.
    ///
    /// controls (e.g. `GrainNoiseMode` picker). Writes the value and
    /// enqueues a snapshot; history commit is left to the caller —
    /// enum-picker selections are rare and coarse enough that a
    /// dedicated commit call-path isn't worth the ceremony.
    func rendered<T: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, T>
    ) -> Binding<T> {
        Binding(
            get: { self.session.document.parameters[keyPath: keyPath] },
            set: {
                self.session.document.parameters[keyPath: keyPath] = $0
                self.session.enqueueCurrentSnapshot()
            }
        )
    }

    func renderedBool(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: { self.session.document.parameters[keyPath: keyPath] },
            set: { self.updateRenderedParameter(keyPath, to: $0) }
        )
    }

    func rawFloat(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>
    ) -> Binding<Float> {
        Binding(
            get: { self.session.document.parameters[keyPath: keyPath] },
            set: { self.updateRAWParameter(keyPath, to: $0) }
        )
    }

    func rawBool(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: { self.session.document.parameters[keyPath: keyPath] },
            set: { self.updateRAWParameter(keyPath, to: $0) }
        )
    }

    func rawTemperatureEnabled() -> Binding<Bool> {
        Binding(
            get: { self.session.document.parameters.rawTemperatureEnabled },
            set: { self.updateRAWTemperatureEnabled($0) }
        )
    }

    func proRAWEnabled() -> Binding<Bool> {
        Binding(
            get: { self.session.document.parameters.proRAWEnabled },
            set: { self.updateProRAWEnabled($0) }
        )
    }

    // MARK: - Enable-mask (F4.2)

    /// Binding for a single parameter's bypass bit.
    ///
    /// The toggle reflects
    /// whether the parameter is active (`true`) or bypassed (`false`).
    /// Writing either side of the binding flips the bit in
    /// `EditParameters.enabledMask`, re-enqueues the current snapshot
    /// through the pipeline, and commits the change to history so undo
    /// covers bypass gestures too.
    func enabledBinding(for bit: EditSnapshot.ParameterMask) -> Binding<Bool> {
        Binding(
            get: { self.session.document.parameters.enabledMask.contains(bit) },
            set: { isEnabled in
                var mask = self.session.document.parameters.enabledMask
                if isEnabled {
                    mask.insert(bit)
                } else {
                    mask.remove(bit)
                }
                guard mask != self.session.document.parameters.enabledMask else { return }
                self.session.document.parameters.enabledMask = mask
                self.session.enqueueCurrentSnapshot()
                self.commitCurrentSnapshotToHistory()
            }
        )
    }

    /// Whether the enable toggle for `keyPath` should be interactive.
    /// `true` when the current slider value differs from its baseline
    /// (there's something to bypass); `false` when the slider is at its
    /// baseline (the toggle is visually latent — nothing to toggle).
    func isToggleInteractive(for keyPath: KeyPath<EditSnapshot, Float>) -> Bool {
        session.document.photoEdit.snapshot[keyPath: keyPath] != baseline[keyPath: keyPath]
    }

    // MARK: - Tone curve / Color Mix bindings

    /// Two-way binding into a single tone-curve channel.
    ///
    /// (composite / R / G / B). The future curve-editor section binds
    /// to this and commits the new `outputs` array; the setter triggers
    /// a snapshot enqueue + history commit just like a slider edit.
    func toneCurveBinding(
        for keyPath: WritableKeyPath<ToneCurveData, ToneCurveChannel>
    ) -> Binding<ToneCurveChannel> {
        Binding(
            get: { self.session.document.parameters.toneCurve[keyPath: keyPath] },
            set: { newValue in
                self.session.document.parameters.toneCurve[keyPath: keyPath] = newValue
                self.session.enqueueCurrentSnapshot()
                self.commitCurrentSnapshotToHistory()
            }
        )
    }

    /// Two-way binding into a single HSL band's adjustment.
    ///
    /// The future
    /// Color Mix section binds to this per band.
    func hslBinding(for band: HSLBand) -> Binding<HSLAdjustment> {
        Binding(
            get: { self.session.document.parameters.hslAdjustments[band] },
            set: { newValue in
                self.session.document.parameters.hslAdjustments[band] = newValue
                self.session.enqueueCurrentSnapshot()
                self.commitCurrentSnapshotToHistory()
            }
        )
    }
}
