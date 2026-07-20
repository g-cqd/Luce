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
/// orchestrator (`EditorPresenter`) can force a commit after reset /
/// applyTransfer / photo switch.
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

    /// The live document — exposed so the panel can gate sections on
    /// `document.capabilities` and read `document.parameters` in
    /// conditional content.
    var document: ImageDocument { session.document }

    /// Per-photo baseline snapshot. `ValueSlider` "reset to default"
    /// snaps to these values rather than the global
    /// `EditParameters.default*` constants so reset preserves the
    /// photo's load-time appearance.
    var baseline: EditSnapshot { session.document.baselineSnapshot }

    /// Whether the Depth adjustment category should be shown. True when the
    /// source carries captured depth (`capabilities.supportsDepth`) OR the
    /// user enabled the Vision AI-matte fallback, which synthesises a matte
    /// at install so the depth effects have data to consume. Without either,
    /// every depth effect silently no-ops, so the category is hidden —
    /// mirroring how RAW-develop is gated on `supportsRAWDevelopment`.
    var supportsDepthAdjustments: Bool {
        session.document.capabilities.supportsDepth || session.allowsDepthAIFallback
    }

    // MARK: - Layer stack (Slice 3) — read-through

    /// The document-owned effect stack, in execution order. Read-through so the
    /// layer panel binds to a single source of truth (`@Observable` propagates
    /// mutations). Writes go through the ops below, never by mutating this.
    var layers: [EffectLayer] { session.document.layers }

    /// The id of the layer currently focused for editing, or `nil` when the
    /// panel is in its normal tabbed mode. Selecting a row focuses it; the
    /// adjustment panel then filters to that layer's kind (§5.1).
    var focusedLayerID: EffectLayer.ID?

    /// The focused layer resolved against the live stack, or `nil` when nothing
    /// is focused **or** the focused layer was removed out from under the focus
    /// (so the panel falls back to the tabbed view without a dangling id).
    var focusedLayer: EffectLayer? {
        guard let focusedLayerID else { return nil }
        return session.document.layers.first { $0.id == focusedLayerID }
    }

    /// Effect kinds the user can add as new layers — every non-terminal
    /// ``EffectKind`` (RAW is not a layer, §5.1; frames stay terminal and are
    /// not addable this slice, §4.4). Ordered by the pipeline's default order so
    /// the picker reads top-of-chain to bottom.
    var addableKinds: [EffectKind] {
        EffectRegistry.defaultOrder.filter { !$0.isTerminal }
    }

    /// The parameter buffer the focused-layer editor reads and writes.
    ///
    /// **Bridge-era seam (design §5.1).** The layer system's end state points
    /// each focused layer at its own typed parameter payload. In the bridge
    /// there are no per-layer payloads yet, so the focused layer's buffer *is*
    /// the document's flat `EditParameters` — the single slot per effect kind.
    /// The section views' key paths (`\.grainIntensity`, …) therefore resolve
    /// unchanged and need no edits, and re-pointing the factories here is
    /// byte-identical for the default one-layer-per-kind stack.
    ///
    /// **Documented limitation (converges in a later slice).** Because every
    /// layer of a given kind shares this one flat buffer, two layers of the
    /// *same* kind edit the same parameters. Focus-to-edit is therefore correct
    /// for the default stack (at most one layer per kind); it deliberately does
    /// **not** fake per-layer isolation for duplicates. RAW / global state stays
    /// on the flat `EditParameters` regardless (the `raw*` factories below are
    /// intentionally not retargeted).
    private var focusedBuffer: EditParameters { session.document.parameters }

    // MARK: - Init

    init(session: EditorSession, undoController: UndoController) {
        self.session = session
        self.undoController = undoController
    }

    // MARK: - Intent surface

    /// Apply a rendered (non-RAW) `Float` parameter change. Schedules a
    /// 33 ms snapshot enqueue and a 100 ms history-commit debounce.
    /// Switching keypath flushes the pending commit so the prior
    /// slider's final value isn't coalesced with the new one.
    func updateRenderedParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>,
        to value: Float
    ) {
        if let pending = undoController.pendingKeyPath, pending != keyPath {
            undoController.cancelScheduledCommit()
            commitCurrentSnapshotToHistory()
        }
        undoController.pendingKeyPath = keyPath
        focusedBuffer[keyPath: keyPath] = value
        session.scheduleSnapshotEnqueue()
        scheduleHistoryCommit()
    }

    /// Apply a rendered `Bool` parameter change. Commits immediately —
    /// there's no scrubbing to coalesce.
    func updateRenderedParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>,
        to value: Bool
    ) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        focusedBuffer[keyPath: keyPath] = value
        session.scheduleSnapshotEnqueue()
        commitCurrentSnapshotToHistory()
    }

    /// Apply a RAW `Float` parameter change. Routes through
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

    /// Toggle the custom-white-balance RAW surface. When enabling, seed
    /// temperature/tint from the decoder's neutral reference so the UI
    /// starts visually neutral.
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

    /// Toggle ProRAW processing. Forces a full RAW reload and commits
    /// the snapshot immediately — ProRAW toggling is an unambiguous
    /// user intent, not a scrub.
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
    /// Flips the session's `isScrubbing` flag — no other side effects;
    /// the rendered-param path already coalesces through
    /// `scheduleSnapshotEnqueue`.
    func setRenderedAdjustmentEditing(_ isEditing: Bool) {
        session.setRenderedAdjustmentEditing(isEditing)
    }

    /// Direct snapshot enqueue, bypassing the typed intent methods.
    /// Used by the generic `rendered(_:)` binding for values whose
    /// edits don't need history coalescing (e.g. enum-picker
    /// selections — the user can always pick again).
    func enqueueCurrentSnapshot() {
        session.enqueueCurrentSnapshot()
    }

    // MARK: - History commit (also used by reset / transfer paths)

    /// Force a history commit for the current snapshot. Safe to call
    /// repeatedly — `UndoController.commit(current:onCommit:)` dedupes
    /// against the HEAD snapshot.
    func commitCurrentSnapshotToHistory() {
        undoController.commit(current: session.document.photoEdit) { [weak self] _, _ in
            self?.session.updateEditedBadge()
            self?.session.schedulePersistence()
        }
    }

    // MARK: - Layer stack (Slice 3) — focus + mutations

    /// Focuses a layer for editing: the panel filters its adjustment sections
    /// to this layer's kind (§5.1). Idempotent for the already-focused layer.
    func focus(_ id: EffectLayer.ID) {
        focusedLayerID = id
    }

    /// Clears focus, returning the panel to its normal tabbed mode.
    func clearFocus() {
        focusedLayerID = nil
    }

    /// Adds a new layer for `kind`, focuses it, and records **exactly one** undo
    /// step. A discrete gesture: cancels any pending debounced commit and
    /// commits immediately (like a `Bool` toggle), so the add is atomic in
    /// history. Re-render flows through the standard enqueue — the document's
    /// canonical stack (now user-curated) drives the pipeline unchanged.
    func addLayer(kind: EffectKind) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        let added = session.document.addLayer(kind)
        focusedLayerID = added.id
        session.enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    /// Removes a layer and records exactly one undo step. Clears focus when the
    /// removed layer was the focused one so the panel doesn't dangle.
    func removeLayer(_ id: EffectLayer.ID) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        if focusedLayerID == id { focusedLayerID = nil }
        session.document.removeLayer(id: id)
        session.enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    /// Reorders the stack from a SwiftUI `.onMove` and records exactly one undo
    /// step. Frames stay pinned last (the document clamps via
    /// ``EffectStackOps``). A no-op reorder pushes nothing (the resulting
    /// `PhotoEdit` equals HEAD).
    func moveLayers(fromOffsets: IndexSet, toOffset: Int) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        session.document.moveLayers(fromOffsets: fromOffsets, toOffset: toOffset)
        session.enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    /// Toggles a layer's enable (the non-destructive bypass) and records exactly
    /// one undo step.
    func setLayerEnabled(_ id: EffectLayer.ID, _ isEnabled: Bool) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        session.document.setLayerEnabled(id: id, isEnabled: isEnabled)
        session.enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    /// Live binding for a layer's opacity slider (design §5.2, Slice 4). The
    /// getter resolves against the live stack so the row always reflects the
    /// committed value; the setter routes through ``setLayerOpacity(_:_:)``.
    func layerOpacityBinding(for id: EffectLayer.ID) -> Binding<Float> {
        Binding(
            get: { self.session.document.layers.first { $0.id == id }?.opacity ?? 1 },
            set: { self.setLayerOpacity(id, $0) }
        )
    }

    /// Sets a layer's opacity from the per-layer slider. A **continuous drag**,
    /// so it coalesces into exactly one undo step via the existing 100 ms
    /// history debounce (design §7) — every mid-drag tick reschedules the pending
    /// commit; the render re-enqueues live so the canvas tracks the drag. A
    /// pending *parameter*-slider commit is flushed first so the two gestures
    /// don't merge into one step.
    func setLayerOpacity(_ id: EffectLayer.ID, _ opacity: Float) {
        if undoController.pendingKeyPath != nil {
            undoController.cancelScheduledCommit()
            commitCurrentSnapshotToHistory()
            undoController.pendingKeyPath = nil
        }
        session.document.setLayerOpacity(id: id, opacity: opacity)
        session.enqueueCurrentSnapshot()
        scheduleHistoryCommit()
    }

    /// Picks a layer's blend mode from the per-layer picker. A **discrete
    /// gesture** (like toggle / reorder), so it commits **immediately** — exactly
    /// one undo step (design §7).
    func setLayerBlendMode(_ id: EffectLayer.ID, _ blendMode: BlendMode) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        session.document.setLayerBlendMode(id: id, blendMode: blendMode)
        session.enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    /// The `AdjustmentCategory` whose section edits the focused layer's kind, or
    /// `nil` when nothing is focused. Drives the panel's focused-editor section
    /// filtering (§5.1).
    var focusedCategory: AdjustmentCategory? {
        focusedLayer.map { AdjustmentCategory(effectKind: $0.kind) }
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
            get: { self.focusedBuffer[keyPath: keyPath] },
            set: { self.updateRenderedParameter(keyPath, to: $0) }
        )
    }

    /// Generic rendered-parameter binding for non-Float / non-Bool
    /// controls (e.g. `GrainNoiseMode` picker). Writes the value and
    /// enqueues a snapshot; the history commit is left to the caller —
    /// enum-picker selections are rare and coarse enough not to need
    /// dedicated coalescing.
    func rendered<T: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, T>
    ) -> Binding<T> {
        Binding(
            get: { self.focusedBuffer[keyPath: keyPath] },
            set: {
                self.focusedBuffer[keyPath: keyPath] = $0
                self.session.enqueueCurrentSnapshot()
            }
        )
    }

    func renderedBool(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: { self.focusedBuffer[keyPath: keyPath] },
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

    // MARK: - Enable-mask

    /// Binding for a single parameter's bypass bit — `true` = active,
    /// `false` = bypassed. Writing the binding flips the bit in
    /// `EditParameters.enabledMask`, re-enqueues the snapshot, and
    /// commits to history so undo covers bypass gestures too.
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

    // MARK: - Tone curve intents (debounced history)

    /// Live control-point outputs for one tone-curve channel — the editor's
    /// read path.
    func toneCurveOutputs(
        for channel: WritableKeyPath<ToneCurveData, ToneCurveChannel>
    ) -> [Float] {
        focusedBuffer.toneCurve[keyPath: channel].outputs
    }

    /// Whether the whole tone curve is untouched.
    var isToneCurveIdentity: Bool {
        focusedBuffer.toneCurve.isIdentity
    }

    /// Moves one control point of a tone-curve channel. Enqueues a live
    /// preview immediately and *debounces* the history commit (100 ms), so a
    /// handle drag coalesces into a single undo step rather than one entry
    /// per frame — matching the coalescing `updateRenderedParameter` gives
    /// slider drags.
    func updateToneCurve(
        channel: WritableKeyPath<ToneCurveData, ToneCurveChannel>,
        pointIndex: Int,
        output: Float
    ) {
        var data = focusedBuffer.toneCurve
        guard pointIndex >= 0, pointIndex < data[keyPath: channel].outputs.count else { return }
        let clamped = min(max(output, 0), 1)
        guard abs(data[keyPath: channel].outputs[pointIndex] - clamped) > 1e-5 else { return }
        data[keyPath: channel].outputs[pointIndex] = clamped
        focusedBuffer.toneCurve = data
        session.scheduleSnapshotEnqueue()
        scheduleHistoryCommit()
    }

    /// Resets one tone-curve channel to identity (immediate commit — a
    /// discrete gesture with nothing to coalesce).
    func resetToneCurve(channel: WritableKeyPath<ToneCurveData, ToneCurveChannel>) {
        guard !focusedBuffer.toneCurve[keyPath: channel].isIdentity else { return }
        focusedBuffer.toneCurve[keyPath: channel] = .identity
        session.scheduleSnapshotEnqueue()
        commitCurrentSnapshotToHistory()
    }

    // MARK: - HSL / Color Mix intents (debounced history)

    /// Two-way binding into one component (hue / saturation / luminance) of
    /// one HSL band. Writes enqueue a live preview and debounce the history
    /// commit, so a slider drag is a single undo step.
    func hslBinding(
        _ band: HSLBand,
        _ component: WritableKeyPath<HSLAdjustment, Float>
    ) -> Binding<Float> {
        Binding(
            get: { self.focusedBuffer.hslAdjustments[band][keyPath: component] },
            set: { self.updateHSL(band, component, to: $0) }
        )
    }

    func updateHSL(
        _ band: HSLBand,
        _ component: WritableKeyPath<HSLAdjustment, Float>,
        to value: Float
    ) {
        var adjustment = focusedBuffer.hslAdjustments[band]
        let clamped = min(max(value, -1), 1)
        guard abs(adjustment[keyPath: component] - clamped) > 1e-5 else { return }
        adjustment[keyPath: component] = clamped
        focusedBuffer.hslAdjustments[band] = adjustment
        session.scheduleSnapshotEnqueue()
        scheduleHistoryCommit()
    }

    /// Resets one HSL band to identity (immediate commit).
    func resetHSLBand(_ band: HSLBand) {
        guard !focusedBuffer.hslAdjustments[band].isIdentity else { return }
        focusedBuffer.hslAdjustments[band] = .identity
        session.scheduleSnapshotEnqueue()
        commitCurrentSnapshotToHistory()
    }

    /// Whether a given band is untouched — drives per-band reset chrome.
    func isHSLBandIdentity(_ band: HSLBand) -> Bool {
        focusedBuffer.hslAdjustments[band].isIdentity
    }
}
