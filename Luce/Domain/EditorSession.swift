import CoreImage
import Dependence
import Foundation

/// Owns the editor's pipeline-side state: the `ImageDocument`, the
/// shared `ImagePipeline` / `ProcessingCoordinator`, the async loops
/// that feed the GPU and consume rendered frames, plus the debounced
/// RAW-redecode and persistence schedulers.
///
/// Extracted from `EditorPresenter` so undo, HQ, and export can keep
/// composing without knowing how the pipeline is stitched together.
/// The session does not know about `UndoController`, the HQ overlay,
/// or preset/export flows — the owning orchestrator (today
/// `EditorPresenter`, tomorrow `EditorPresenter`) wires those via
/// injected callbacks (`onPipelineRestarted`, `onDocumentInstalled`,
/// `onSnapshotCommitted`).
///
/// Threading: `@MainActor`. The coordinator itself runs on a detached
/// background task; rendered frames return here on the main actor.
@MainActor
@Observable
final class EditorSession {
    // MARK: - Observable state

    var document = ImageDocument()
    var processedImage: CGImage?
    var isProcessing: Bool = false
    var activePhotoID: String?
    private(set) var editedPhotoIDs: Set<String> = []

    /// Live four-channel histogram of `processedImage`.
    ///
    /// Recomputed on a
    /// background task each time the canvas paints a new frame, with
    /// throttling baked into `recomputeHistogram` so a fast slider
    /// scrub doesn't queue dozens of computations.
    ///
    /// Apple sample: *Specifying histograms with vImage*. The data is
    /// purely decorative — the canvas overlay reads this and the
    /// editor never branches on it.
    private(set) var histogram: ImageHistogram = .empty
    private var histogramTask: Task<Void, Never>?
    private var pendingHistogramSource: CGImage?

    /// Which image the canvas should display.
    ///
    /// Flipping to `.showingBefore`
    /// does not touch the edit state — the user's adjustments are preserved.
    /// `EditorScreen` reads this to hand `processedImage` or
    /// `baselineProcessedImage` to `ImageCanvas`.
    var viewMode: EditorViewMode = .edited

    /// One-shot render of the current document against.
    ///
    /// `document.baselineSnapshot` — the photo as it looked at load time.
    /// Populated shortly after `install(payload:)` completes; cleared when
    /// the document is swapped out. Nil while the render is in flight or
    /// before any photo is loaded.
    private(set) var baselineProcessedImage: CGImage?

    /// True while the user is actively dragging any slider — either a.
    ///
    /// rendered-parameter slider or a RAW-parameter slider. Drives
    /// downstream scrub-aware behavior (F2.4 reduced-resolution preview
    /// tier, F2.6 HQ viewport defer). Flipped by
    /// `setRenderedAdjustmentEditing(_:)` and `setRawAdjustmentEditing(_:)`.
    private(set) var isScrubbing: Bool = false

    /// Bumped every time the source CIImage feeding the pipeline is.
    ///
    /// (re)materialized — photo install, RAW redecode, history-snapshot
    /// apply that triggers a redecode, or `clearActivePhoto`. Consumed
    /// by `HQPreviewRenderer` as the cache key for the demosaic'd
    /// source texture: same generation means the cached texture is
    /// still valid, different generation drops it.
    private(set) var sourceGeneration: UInt64 = 0

    // MARK: - Pipeline

    let pipeline: ImagePipeline

    /// `MetalContext` resolved once in `init` and reused for every.
    ///
    /// pipeline restart. Replaces the per-restart `@Dependency(\.metalContext)`
    /// read that re-traversed the resolution chain on each photo swap /
    /// RAW redecode commit. The context is a process-wide singleton — once
    /// `prepareDependencies` runs in `LuceApp.init` the value is stable
    /// for the process lifetime.
    private let metal: MetalContext

    private var coordinator: ProcessingCoordinator?
    private var processingLoopTask: Task<Void, Never>?
    private var renderLoopTask: Task<Void, Never>?
    private var conversionTask: Task<Void, Never>?
    private var rawDecodeTask: Task<Void, Never>?
    private var persistenceTask: Task<Void, Never>?
    private var baselineRenderTask: Task<Void, Never>?

    // MARK: - Persistence

    private let photoEditStore: PhotoEditStore

    // MARK: - Dependencies

    /// Persisted user preferences (preview color space, HDR override).
    ///
    /// Replaces the former `AppSettings.shared` singleton. Read on the
    /// MainActor at the call sites in `startProcessingPipeline`,
    /// `enqueueCurrentSnapshot`, and `scheduleBaselineRender` so values
    /// hop into detached tasks as plain `Sendable` snapshots.
    @ObservationIgnored
    @Dependency(\.appSettings) private var appSettings

    // MARK: - RAW editing mode

    /// Settable by the orchestrator. `setRawAdjustmentEditing(_:)` is
    /// the slider-drag entry point that also schedules a non-draft
    /// redecode when editing ends; call sites that only need to flip
    /// the flag (e.g. preset / transfer apply where the caller issues
    /// its own redecode) should write the field directly.
    var isEditingRAWAdjustment: Bool = false

    // MARK: - Callbacks

    /// Fired whenever the processing pipeline is (re)enqueued with a.
    ///
    /// fresh snapshot. Orchestrators use this to drop a stale HQ
    /// overlay (the overlay was rendered against an older snapshot).
    var onPipelineInvalidate: (@MainActor () -> Void)?

    /// Fired after `install(payload:)` finishes seeding the document.
    ///
    /// and starting the pipeline. The orchestrator uses the snapshot
    /// to seed the undo baseline.
    var onDocumentInstalled: (@MainActor (EditSnapshot) -> Void)?

    // MARK: - Shared render context

    /// Shared CIContext for CGImage rendering.
    ///
    /// Thread-safe.
    private static let renderContext: CIContext = {
        CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB(),
            .cacheIntermediates: false,
        ])
    }()

    // MARK: - Init / deinit

    init(photoEditStore: PhotoEditStore = PhotoEditStore()) {
        self.photoEditStore = photoEditStore

        // Resolve `metalContext` once and cache. Used both for the initial
        // `pipeline` construction and (later) for the `ProcessingCoordinator`
        // restart in `startProcessingPipeline` — the previous code re-read
        // it on every restart.
        @Dependency(\.metalContext) var metalContext
        self.metal = metalContext
        self.pipeline = ImagePipeline(metal: metalContext)
    }

    isolated deinit {
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        conversionTask?.cancel()
        rawDecodeTask?.cancel()
        persistenceTask?.cancel()
        baselineRenderTask?.cancel()
    }

    // MARK: - Pipeline lifecycle

    /// Initializes the processing coordinator and starts the
    /// edit→process→render loop against the current document.
    func startProcessingPipeline() {
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        conversionTask?.cancel()

        guard let sourceImage = document.previewImage ?? document.originalImage else { return }

        // The source CIImage is about to be (re)installed into the
        // pipeline. HQ overlay's cached source texture, keyed by this
        // generation, is now stale — bump so the next HQ render
        // re-uploads.
        sourceGeneration &+= 1

        let newCoordinator = ProcessingCoordinator(
            effects: ImagePipeline.defaultEffects(),
            metal: self.metal
        )
        self.coordinator = newCoordinator

        processingLoopTask = Task.detached(priority: .userInitiated) {
            await newCoordinator.start(with: sourceImage)
        }

        // Decouple CGImage materialization from the coordinator's render
        // loop via a `.bufferingNewest(1)` intermediate stream. The render
        // loop forwards CIImages as fast as the coordinator emits them; a
        // dedicated converter task pulls the latest CIImage, runs
        // `createCGImage` on a detached thread, and writes
        // `processedImage`. If conversion lags behind GPU output, newer
        // CIImages replace older ones in the intermediate buffer so the
        // converter always picks up the freshest frame next iteration.
        let (conversionStream, conversionContinuation) = AsyncStream.makeStream(
            of: CIImage.self,
            bufferingPolicy: .bufferingNewest(1))

        renderLoopTask = Task {
            for await processedCIImage in newCoordinator.renderStream {
                guard !Task.isCancelled else { break }
                conversionContinuation.yield(processedCIImage)
            }
            conversionContinuation.finish()
        }

        conversionTask = Task { [weak self] in
            let ctx = Self.renderContext
            for await ciImage in conversionStream {
                guard let self, !Task.isCancelled else { break }

                let outputColorSpace = previewOutputColorSpace()
                // `currentEDRHeadroom` drifts per-frame (thermals,
                // ambient). Read it on @MainActor here so the detached
                // conversion sees a frozen target.
                let targetHeadroom: CGFloat =
                    isCanvasHDR ? EDRDisplay.currentHeadroom : 1.0
                let cgImage = await Task.detached(priority: .userInitiated) {
                    let displayMapped = SystemToneMap.applying(
                        ciImage, targetHeadroom: targetHeadroom)
                    return ctx.createCGImage(
                        displayMapped,
                        from: displayMapped.extent,
                        format: .RGBAh,
                        colorSpace: outputColorSpace
                    )
                }.value

                self.processedImage = cgImage
                self.isProcessing = false
                if let cgImage {
                    self.scheduleHistogramRecompute(source: cgImage)
                }
            }
        }

        enqueueCurrentSnapshot()
    }

    /// Schedules a histogram recomputation on a background task.
    ///
    /// If a
    /// recompute is already in flight, the latest `source` overwrites
    /// the pending one — the previous computation finishes and the
    /// next iteration immediately picks up the freshest frame. This
    /// gives at most one stale histogram between scrub frames, with
    /// no queue growth.
    private func scheduleHistogramRecompute(source: CGImage) {
        pendingHistogramSource = source
        guard histogramTask == nil else { return }
        histogramTask = Task.detached(priority: .utility) { [weak self] in
            while true {
                guard let nextSource = await self?.takeNextHistogramSource() else { break }
                let computed = HistogramComputer.compute(nextSource)
                await self?.applyHistogram(computed)
            }
            await self?.finishHistogramTask()
        }
    }

    private func takeNextHistogramSource() -> CGImage? {
        defer { pendingHistogramSource = nil }
        return pendingHistogramSource
    }

    private func applyHistogram(_ value: ImageHistogram) {
        histogram = value
    }

    private func finishHistogramTask() {
        histogramTask = nil
    }

    /// Tears the running pipeline down but leaves the document in.
    ///
    /// place. Used when swapping photos so the old coordinator can't
    /// race with the new document.
    func stopProcessingPipeline() {
        coordinator?.stop()
        coordinator = nil
        processingLoopTask?.cancel()
        processingLoopTask = nil
        renderLoopTask?.cancel()
        renderLoopTask = nil
        conversionTask?.cancel()
        conversionTask = nil
        rawDecodeTask?.cancel()
    }

    /// `true` when the current render is producing HDR pixels: the.
    ///
    /// source carries extended-range data, the user hasn't opted out,
    /// the active scene has EDR headroom, and the per-photo HDR
    /// toggle is on. Mirrors `EditorPresenter.isCanvasHDR` — both
    /// gates must agree so the conversion task picks the same output
    /// color space that the canvas style allows via
    /// `Image.allowedDynamicRange(.high)`.
    private var isCanvasHDR: Bool {
        document.parameters.sourceHasHDRData
            && document.photoEdit.snapshot.hdrEnabled
            && !appSettings.disableHDRRendering
            && !EDRDisplay.lacksHeadroom
    }

    /// Output color space for the `CIContext.createCGImage` conversion.
    ///
    /// path. Extended-linear Display P3 when HDR is live (so headroom
    /// survives into SwiftUI), otherwise the user-chosen preview color
    /// space (Display P3 or sRGB) which clamps to SDR.
    private func previewOutputColorSpace() -> CGColorSpace {
        if isCanvasHDR {
            return CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
                ?? appSettings.previewColorSpace.cgColorSpace
        }
        return appSettings.previewColorSpace.cgColorSpace
    }

    /// Enqueues the current document snapshot for processing.
    ///
    /// Invalidates
    /// any HQ overlay via `onPipelineInvalidate` (the overlay's source
    /// snapshot has now been superseded).
    ///
    /// HDR is force-disabled when either the user opted out
    /// (`appSettings.disableHDRRendering`) **or** the active display
    /// has no usable EDR headroom (`EDRDisplay.lacksHeadroom`). The
    /// second check prevents HDR-flagged renders from looking broken
    /// on SDR-only screens; see Apple's *Determining support for EDR
    /// values* sample.
    func enqueueCurrentSnapshot() {
        guard let coordinator else { return }
        var snapshot = document.photoEdit.snapshot
        if appSettings.disableHDRRendering || EDRDisplay.lacksHeadroom {
            snapshot.hdrEnabled = false
        }
        // `hslImplementation` is an app-wide setting, not a per-photo
        // edit. Inject the current value so changes in the Pipeline
        // Settings sheet take effect on the next re-enqueue.
        snapshot.hslImplementation = appSettings.hslImplementation
        isProcessing = true
        onPipelineInvalidate?()
        coordinator.enqueue(snapshot)
    }

    /// Enqueue the current snapshot for processing.
    ///
    /// Formerly a 33ms
    /// debounce; now a thin pass-through to `enqueueCurrentSnapshot` —
    /// `ProcessingCoordinator.editStream` uses `.bufferingNewest(1)`,
    /// so rapid slider frames coalesce at the stream boundary without
    /// capping enqueue rate to 30 Hz on ProMotion devices.
    ///
    /// Kept as a method (rather than inlining `enqueueCurrentSnapshot`
    /// at every call site) because it's the documented entry point for
    /// intent methods in `AdjustmentPresenter` and the RAW-fallback
    /// path in `scheduleCurrentRAWRedecode`.
    func scheduleSnapshotEnqueue() {
        enqueueCurrentSnapshot()
    }

    // MARK: - Before/after baseline

    /// Renders the current document against `document.baselineSnapshot`.
    ///
    /// once and caches the result in `baselineProcessedImage`. Used by
    /// `EditorViewMode.showingBefore` so the canvas can swap to the
    /// unedited image with zero pipeline work during the toggle.
    ///
    /// Cheap for the common case: because `baselineSnapshot` represents
    /// the photo's load-time neutral state, every effect reports
    /// `isActive == false` and `ImagePipeline.process(image:snapshot:)`
    /// short-circuits to the source CIImage — no Metal work, only the
    /// RGBA16F `createCGImage` conversion runs.
    func scheduleBaselineRender() {
        baselineRenderTask?.cancel()

        guard let sourceImage = document.previewImage ?? document.originalImage else {
            baselineProcessedImage = nil
            return
        }
        let baseline = document.baselineSnapshot
        let pipeline = self.pipeline
        let ctx = Self.renderContext
        let outputColorSpace = previewOutputColorSpace()
        let targetHeadroom: CGFloat =
            isCanvasHDR ? EDRDisplay.currentHeadroom : 1.0

        baselineRenderTask = Task { [weak self] in
            let cgImage: CGImage? = await Task.detached(priority: .utility) {
                do {
                    let rendered = try await pipeline.process(
                        image: sourceImage,
                        snapshot: baseline
                    )
                    let displayMapped = SystemToneMap.applying(
                        rendered, targetHeadroom: targetHeadroom)
                    return ctx.createCGImage(
                        displayMapped,
                        from: displayMapped.extent,
                        format: .RGBAh,
                        colorSpace: outputColorSpace
                    )
                } catch {
                    return nil
                }
            }.value

            guard let self, !Task.isCancelled else { return }
            self.baselineProcessedImage = cgImage
        }
    }

    // MARK: - Document lifecycle

    /// Installs a freshly-loaded payload: flushes any pending commit.
    ///
    /// for the outgoing photo, tears the pipeline down, swaps the
    /// document in, restores the persisted edit, and restarts the
    /// pipeline. Emits `onDocumentInstalled` with the final snapshot.
    func install(payload: ImageDocument.LoadPayload) async {
        await flushPendingEditPersistence()

        stopProcessingPipeline()
        baselineRenderTask?.cancel()
        baselineProcessedImage = nil
        viewMode = .edited

        isEditingRAWAdjustment = false
        document = ImageDocument(payload: payload)
        activePhotoID = payload.persistentID
        await restorePersistedEditIfAvailable()
        startProcessingPipeline()
        scheduleBaselineRender()

        onDocumentInstalled?(document.photoEdit.snapshot)
    }

    /// Drops the active photo: cancels the running pipeline, clears the.
    ///
    /// document, nils `processedImage`. Leaves edit badges intact.
    func clearActivePhoto() {
        activePhotoID = nil
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        baselineRenderTask?.cancel()
        onPipelineInvalidate?()
        document = ImageDocument()
        processedImage = nil
        baselineProcessedImage = nil
        viewMode = .edited
    }

    /// Resets the current document to its per-photo baseline (load-time
    /// neutral state), then restarts / re-enqueues as appropriate.
    func resetToBaseline() {
        PhotoEdit(snapshot: document.baselineSnapshot).apply(to: document.parameters)
        isEditingRAWAdjustment = false
        updateEditedBadge()

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: document.parameters.proRAWEnabled)
            startProcessingPipeline()
            return
        }

        if document.hasRAWData {
            scheduleCurrentRAWRedecode()
            return
        }

        enqueueCurrentSnapshot()
    }

    /// Applies a history snapshot (undo / redo) to the document.
    ///
    /// The
    /// owning orchestrator should have set the undo-history guard
    /// before calling so the resulting re-render doesn't push a new
    /// history entry.
    func applyHistorySnapshot(_ snapshot: EditSnapshot) {
        rawDecodeTask?.cancel()
        isEditingRAWAdjustment = false

        PhotoEdit(snapshot: snapshot).apply(to: document.parameters)

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: snapshot.proRAWEnabled)
            startProcessingPipeline()
            scheduleBaselineRender()
            return
        }

        if document.hasRAWData {
            document.rawSettings = Self.buildRAWSettings(from: snapshot)
            document.redecodeRAW(draft: false)
            startProcessingPipeline()
            scheduleBaselineRender()
            return
        }

        enqueueCurrentSnapshot()
    }

    // MARK: - RAW redecode

    func setRawAdjustmentEditing(_ isEditing: Bool) {
        guard document.hasRAWData else { return }

        isEditingRAWAdjustment = isEditing
        isScrubbing = isEditing

        guard !isEditing else { return }

        scheduleCurrentRAWRedecode()
    }

    /// Scrub-lifecycle hook for rendered-parameter sliders (non-RAW path).
    ///
    /// Unlike `setRawAdjustmentEditing(_:)` this carries no redecode side
    /// effect — rendered params flow through `scheduleSnapshotEnqueue()`
    /// already — it only tracks the `isScrubbing` flag so downstream
    /// consumers (reduced-resolution preview, HQ viewport defer) can
    /// react to the drag window.
    func setRenderedAdjustmentEditing(_ isEditing: Bool) {
        isScrubbing = isEditing
    }

    /// Routes the rendered-parameter / RAW-parameter path.
    ///
    /// If this is a
    /// RAW document the RAW settings are rebuilt and a debounced
    /// re-decode is scheduled; otherwise falls through to the normal
    /// pipeline enqueue.
    func scheduleCurrentRAWRedecode(
        onNonDraftCommitted: (@MainActor () -> Void)? = nil
    ) {
        guard document.hasRAWData else {
            scheduleSnapshotEnqueue()
            return
        }

        document.rawSettings = buildRAWSettings()

        let redecodePlan = EditorSession.rawRedecodePlan(
            isEditingRAWAdjustment: isEditingRAWAdjustment
        )
        scheduleRAWRedecode(
            draft: redecodePlan.draft,
            delayMilliseconds: redecodePlan.delayMilliseconds,
            onNonDraftCommitted: onNonDraftCommitted
        )
    }

    /// Debounced RAW re-decode.
    ///
    /// Waits `delayMilliseconds` for rapid
    /// slider changes to settle, then re-decodes with the requested
    /// quality and restarts the pipeline. When a non-draft decode
    /// lands, fires `onNonDraftCommitted` so the orchestrator can
    /// commit the settled snapshot to history.
    func scheduleRAWRedecode(
        draft: Bool,
        delayMilliseconds: Int,
        onNonDraftCommitted: (@MainActor () -> Void)? = nil
    ) {
        rawDecodeTask?.cancel()
        rawDecodeTask = Task { [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard let self, !Task.isCancelled else { return }
            self.document.redecodeRAW(draft: draft)
            self.startProcessingPipeline()
            if !draft {
                // The new decode replaced `previewImage`; the cached
                // baseline render is now stale. Rebaseline non-draft
                // only — draft mode churns during slider scrub and the
                // user isn't viewing the before/after then.
                self.scheduleBaselineRender()
                onNonDraftCommitted?()
            }
        }
    }

    // MARK: - RAW settings

    struct RAWRedecodePlan: Sendable, Equatable {
        let draft: Bool
        let delayMilliseconds: Int
    }

    static func rawRedecodePlan(isEditingRAWAdjustment: Bool) -> RAWRedecodePlan {
        if isEditingRAWAdjustment {
            return RAWRedecodePlan(draft: true, delayMilliseconds: 100)
        }

        return RAWRedecodePlan(draft: false, delayMilliseconds: 0)
    }

    func buildRAWSettings() -> RAWDevelopSettings {
        Self.buildRAWSettings(from: document.photoEdit.snapshot)
    }

    static func buildRAWSettings(from rawSnapshot: EditSnapshot) -> RAWDevelopSettings {
        // Apply F4 enabled-mask so bypassed RAW sliders collapse to their
        // neutral values before CIRAWFilter parameters are derived.
        let snapshot = rawSnapshot.masked()
        return RAWDevelopSettings(
            exposure: snapshot.rawExposure,
            boostAmount: snapshot.rawBoostAmount,
            boostShadowAmount: snapshot.rawBoostShadowAmount,
            shadowBias: snapshot.rawShadowBias,
            edrAmount: snapshot.rawEDRAmount,
            temperature: snapshot.rawTemperatureEnabled ? snapshot.rawTemperature : nil,
            tint: snapshot.rawTemperatureEnabled ? snapshot.rawTint : nil,
            noiseReduction: snapshot.rawNoiseReduction,
            colorNoiseReduction: snapshot.rawColorNoiseReduction,
            sharpness: snapshot.rawSharpness,
            detail: snapshot.rawDetail,
            rawContrast: snapshot.rawContrast != EditParameters.defaultRawContrast
                ? snapshot.rawContrast : nil,
            localToneMap: snapshot.rawLocalToneMap != EditParameters.defaultRawLocalToneMap
                ? snapshot.rawLocalToneMap : nil,
            lensCorrectionEnabled: snapshot.rawLensCorrectionEnabled,
            moireReduction: snapshot.rawMoireReduction,
            gamutMappingEnabled: snapshot.rawGamutMappingEnabled,
            highlightRecoveryEnabled: snapshot.rawHighlightRecoveryEnabled ? true : nil
        )
    }

    // MARK: - Edited badge + persistence

    func updateEditedBadge() {
        let id = document.asset.persistentID
        guard id != PhotoAsset.empty.persistentID else { return }
        if document.parameters.hasChanges {
            editedPhotoIDs.insert(id)
        } else {
            editedPhotoIDs.remove(id)
        }
    }

    func schedulePersistence(delayMilliseconds: Int = 300) {
        persistenceTask?.cancel()
        let persistentID = document.asset.persistentID
        let edit = document.photoEdit

        persistenceTask = Task { [photoEditStore] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard !Task.isCancelled else { return }
            try? await photoEditStore.save(edit, for: persistentID)
        }
    }

    /// Cancels any pending persistence task.
    ///
    /// Used during photo-switch
    /// to let the orchestrator force-commit without a debounce delay.
    func cancelPendingPersistence() {
        persistenceTask?.cancel()
        persistenceTask = nil
    }

    /// Waits for any in-flight persistence write to complete.
    ///
    /// Called
    /// before swapping the document so the outgoing photo's edit is
    /// flushed to disk first.
    func awaitPendingPersistence() async {
        guard let task = persistenceTask else { return }
        await task.value
    }

    /// Flushes any pending edit persistence for the current document.
    ///
    /// Cancels the debounce, invokes `commitAndPersist` so the caller
    /// can push a final history entry through its undo controller,
    /// and awaits any freshly-scheduled persistence task.
    ///
    /// `commitAndPersist` is the orchestrator's hook — it calls back
    /// into the owning VM / presenter to run
    /// `undoController.commit(...)` which in turn schedules
    /// `session.schedulePersistence()`.
    func flushPendingEditPersistence(
        commitAndPersist: (@MainActor () -> Void)? = nil
    ) async {
        guard document.asset.persistentID != PhotoAsset.empty.persistentID else { return }

        cancelPendingPersistence()
        commitAndPersist?()
        await awaitPendingPersistence()
    }

    /// Internal overload used by `install(payload:)` — there the
    /// orchestrator has no opportunity to wire a commit callback
    /// (we're mid-swap) so we just drain any existing task.
    private func flushPendingEditPersistence() async {
        guard document.asset.persistentID != PhotoAsset.empty.persistentID else { return }
        cancelPendingPersistence()
        await awaitPendingPersistence()
    }

    // MARK: - Persisted edit restore

    private func restorePersistedEditIfAvailable() async {
        guard document.asset.persistentID != PhotoAsset.empty.persistentID else { return }
        guard let savedEdit = await photoEditStore.edit(for: document.asset.persistentID) else {
            return
        }

        savedEdit.apply(to: document.parameters)
        updateEditedBadge()

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: document.parameters.proRAWEnabled)
            return
        }

        if document.hasRAWData {
            document.rawSettings = buildRAWSettings()
            document.redecodeRAW(draft: false)
        }
    }
}
