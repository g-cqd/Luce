import AemiRuntime
import CoreImage
import CryptoKit
import Dependence
import Foundation

/// Owns the editor's pipeline-side state: the `ImageDocument`, the
/// shared `ImagePipeline` / `ProcessingCoordinator`, the async loops
/// that feed the GPU and consume rendered frames, plus the debounced
/// RAW-redecode and persistence schedulers.
///
/// Knows nothing about undo, the HQ overlay, or preset/export flows —
/// the owning orchestrator wires those via injected callbacks
/// (`onPipelineInvalidate`, `onDocumentInstalled`).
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

    /// Live four-channel histogram of `processedImage`. Recomputed on a
    /// background task each time the canvas paints a new frame; throttled
    /// in `scheduleHistogramRecompute` so a fast slider scrub queues at
    /// most one stale frame behind the running computation.
    ///
    /// Decorative only — the canvas overlay reads it; the editor never
    /// branches on it.
    private(set) var histogram: ImageHistogram = .empty
    private var histogramTask: Task<Void, Never>?
    private var pendingHistogramSource: CGImage?

    /// Which image the canvas should display. Display state only —
    /// flipping to `.showingBefore` preserves the user's adjustments.
    var viewMode: EditorViewMode = .edited

    /// One-shot render of the current document against
    /// `document.baselineSnapshot` (photo as it looked at load time).
    /// `nil` before the photo is loaded, during the render, and after
    /// `clearActivePhoto`.
    private(set) var baselineProcessedImage: CGImage?

    /// `true` while any slider (rendered or RAW) is actively being
    /// dragged. Drives scrub-aware downstream behavior: reduced-resolution
    /// preview tier, HQ viewport defer. Flipped by
    /// `setRenderedAdjustmentEditing(_:)` and `setRawAdjustmentEditing(_:)`.
    private(set) var isScrubbing: Bool = false

    /// Cache-key for the demosaic'd source texture held by
    /// `HQPreviewRenderer`: same generation → cached texture still valid.
    /// Bumped on every (re)materialization of the source CIImage: photo
    /// install, RAW redecode, history-snapshot apply that triggers a
    /// redecode, `clearActivePhoto`.
    private(set) var sourceGeneration: UInt64 = 0

    /// Resolved depth payload for the active document. `nil` until the
    /// lazy `DepthSource` lookup completes, and for assets that carry no
    /// depth (with no AI-fallback opt-in). Read by `FocusPullCoordinator`
    /// (tap-to-focus) and the depth-aware effect chain.
    ///
    /// Cleared on `clearActivePhoto`; replaced on each `install`. The
    /// previous payload's textures drop on the next ARC drain.
    private(set) var currentDepthData: DepthData?

    /// Guards against late-completing loads racing a photo swap: the
    /// outgoing document's task is cancelled before the new install
    /// begins, so photo N − 1's depth can't overwrite N's.
    private var depthLoadTask: Task<Void, Never>?

    // MARK: - Pipeline

    let pipeline: ImagePipeline

    /// `MetalContext` resolved once in `init` and reused for every
    /// pipeline restart, instead of re-reading `@Dependency(\.metalContext)`
    /// on each restart. The context is a process-wide singleton once
    /// `prepareDependencies` runs in `LuceApp.init`.
    ///
    /// `internal` so `EditorPresenter` can hand the same instance to
    /// `FocusPullCoordinator`, keeping the app on a single GPU queue.
    let metal: MetalContext

    private var coordinator: ProcessingCoordinator?
    private var processingLoopTask: Task<Void, Never>?
    private var renderLoopTask: Task<Void, Never>?
    private var conversionTask: Task<Void, Never>?
    private var rawDecodeTask: Task<Void, Never>?
    private var persistenceTask: Task<Void, Never>?
    private var baselineRenderTask: Task<Void, Never>?
    private var previewCanvasPixelSize: CGSize = .zero

    // MARK: - Persistence

    private let photoEditStore: PhotoEditStore

    // MARK: - Scheduling seams

    /// Clock used by the debounced RAW-redecode and persistence
    /// schedulers. Production passes `ContinuousClock()` (default);
    /// tests inject a `TestClock` and drive time with `advance(by:)`.
    /// Plain `let` — `@Observable` ignores immutable storage.
    private let clock: any Clock<Duration>

    /// Spawn seam for every unstructured task this session creates.
    /// Production passes `LiveTaskProvider()` (a faithful
    /// `Task.init` / `Task.detached` forwarder); tests inject a
    /// `TaskProviderSpy` and await real task completion instead of
    /// polling.
    private let taskProvider: any TaskProvider

    // MARK: - Dependencies

    /// Persisted user preferences (preview color space, HDR override).
    /// Read on the MainActor at each call site and frozen as a plain
    /// `Sendable` snapshot before crossing into detached tasks.
    @ObservationIgnored
    @Dependency(\.appSettings) private var appSettings

    /// Shared depth source. Caches by document ID so repeat visits to
    /// the same photo skip the decode + upload.
    ///
    /// `internal` so `EditorPresenter.makeFocusPullCoordinator` can
    /// inject the same instance into `FocusPullCoordinator` — one
    /// `DepthSource` per process keeps the cache effective across
    /// photo swaps and re-opens.
    @ObservationIgnored
    @Dependency(\.depthSource) var depthSource

    /// Vision-backed matte synthesiser used when the asset carries no
    /// captured depth/matte AND the user has opted into
    /// `appSettings.allowDepthAIFallback`. Result is stuffed into
    /// `currentDepthData.matte` so downstream effects read it identically
    /// to a captured PEM.
    @ObservationIgnored
    @Dependency(\.depthFallback) private var depthFallback

    /// Whether the Vision AI-matte fallback is enabled. When on, the Depth
    /// category stays available even for sources without captured depth,
    /// because `loadDepthDataForCurrentDocument` synthesises a matte at
    /// install so the depth effects have data to consume. Read-through for
    /// `AdjustmentPresenter.supportsDepthAdjustments`.
    var allowsDepthAIFallback: Bool { appSettings.allowDepthAIFallback }

    // MARK: - RAW editing mode

    /// Set via `setRawAdjustmentEditing(_:)` for slider-drag callers
    /// (which also schedules a non-draft redecode on release). Preset /
    /// transfer apply paths write the field directly and issue their
    /// own redecode.
    var isEditingRAWAdjustment: Bool = false

    // MARK: - Callbacks

    /// Fired whenever the processing pipeline is (re)enqueued with a
    /// fresh snapshot, so orchestrators can drop the now-stale HQ overlay.
    var onPipelineInvalidate: (@MainActor () -> Void)?

    /// Fired after `install(payload:)` finishes seeding the document
    /// and starting the pipeline; the orchestrator uses the edit
    /// (snapshot + owned layer stack) to seed the undo baseline.
    var onDocumentInstalled: (@MainActor (PhotoEdit) -> Void)?

    /// Reports a strict native-RAW failure to the owning presenter. Automatic
    /// mode never calls this because it retains compatibility fallback.
    var onNativeRAWEngineFailure: (@MainActor (String) -> Void)?

    // MARK: - Shared render context

    /// Shared CIContext for CGImage rendering. Thread-safe.
    private static let renderContext: CIContext = {
        CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB(),
            .cacheIntermediates: false,
        ])
    }()

    // MARK: - Init / deinit

    init(
        photoEditStore: PhotoEditStore = PhotoEditStore(),
        clock: any Clock<Duration> = ContinuousClock(),
        taskProvider: any TaskProvider = LiveTaskProvider()
    ) {
        self.photoEditStore = photoEditStore
        self.clock = clock
        self.taskProvider = taskProvider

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
        depthLoadTask?.cancel()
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

        // Invalidate HQ overlay's source-texture cache; the next render re-uploads.
        sourceGeneration &+= 1

        let newCoordinator = ProcessingCoordinator(
            effects: ImagePipeline.defaultEffects(),
            metal: self.metal,
            onRenderError: { [weak self] _ in
                await self?.handleRenderFailure()
            },
            onNoWorkNeeded: { [weak self] in
                await self?.handleRenderFailure()
            }
        )
        // Pre-seed in case depth resolved during a no-pipeline window
        // (e.g. between install and the first startProcessingPipeline).
        newCoordinator.setDepthData(currentDepthData)
        self.coordinator = newCoordinator

        let nativePreviewTexture = document.nativePreviewTexture
        processingLoopTask = taskProvider.task(role: .observation, priority: .userInitiated) {
            await Self.runCoordinatorOffMain(
                newCoordinator,
                sourceImage: sourceImage,
                inputTexture: nativePreviewTexture
            )
        }

        // CGImage materialization is decoupled from the GPU render loop
        // via a `.bufferingNewest(1)` intermediate: if conversion lags,
        // newer frames overwrite older ones and the converter wakes onto
        // the freshest.
        let (conversionStream, conversionContinuation) = AsyncStream.makeStream(
            of: CIImage.self,
            bufferingPolicy: .bufferingNewest(1))

        renderLoopTask = taskProvider.task(role: .observation) {
            for await processedCIImage in newCoordinator.renderStream {
                guard !Task.isCancelled else { break }
                conversionContinuation.yield(processedCIImage)
            }
            conversionContinuation.finish()
        }

        conversionTask = taskProvider.task(role: .observation) { [weak self] in
            let ctx = Self.renderContext
            for await ciImage in conversionStream {
                guard let self, !Task.isCancelled else { break }

                let outputColorSpace = previewOutputColorSpace()
                // Snapshot headroom on MainActor — it drifts per-frame
                // (thermals, ambient) so the detached conversion must
                // see a frozen target.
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

                // Re-check cancellation after the suspension. A photo swap
                // (`stopProcessingPipeline`) or `clearActivePhoto` can cancel
                // us while the detached rasterization runs; without this the
                // resumed continuation writes a now-stale frame back into
                // `processedImage`, ghosting the previous photo onto the new
                // (or cleared) canvas.
                guard !Task.isCancelled else { break }

                self.processedImage = cgImage
                self.isProcessing = false
                if let cgImage {
                    self.scheduleHistogramRecompute(source: cgImage)
                }
            }
        }

        enqueueCurrentSnapshot()
    }

    /// Schedules a background histogram recomputation. Repeated calls
    /// while one is in flight overwrite the pending source instead of
    /// queueing — at most one stale histogram between scrub frames,
    /// no queue growth.
    private func scheduleHistogramRecompute(source: CGImage) {
        pendingHistogramSource = source
        guard histogramTask == nil else { return }
        histogramTask = taskProvider.task(role: .work, priority: .utility) { [weak self] in
            while true {
                guard let nextSource = await self?.takeNextHistogramSource() else { break }
                let computed = await Self.computeHistogramOffMain(nextSource)
                await self?.applyHistogram(computed)
            }
            await self?.finishHistogramTask()
        }
    }

    @concurrent
    private nonisolated static func runCoordinatorOffMain(
        _ coordinator: ProcessingCoordinator,
        sourceImage: CIImage,
        inputTexture: SendableMetalTexture?
    ) async {
        await coordinator.start(with: sourceImage, inputTexture: inputTexture)
    }

    @concurrent
    private nonisolated static func computeHistogramOffMain(_ source: CGImage) async -> ImageHistogram {
        HistogramComputer.compute(source)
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

    /// Tears the running pipeline down but leaves the document in place.
    /// Used during photo swap so the outgoing coordinator can't race
    /// with the incoming document.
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

    /// `true` when the render produces HDR pixels: source carries
    /// extended-range data, per-photo HDR toggle is on, user hasn't
    /// opted out, and the active scene has EDR headroom.
    ///
    /// Mirrors `EditorPresenter.isCanvasHDR` — both gates must agree
    /// so the conversion task picks the output color space that the
    /// canvas style admits via `Image.allowedDynamicRange(.high)`.
    private var isCanvasHDR: Bool {
        document.parameters.sourceHasHDRData
            && document.parameters.hdrEnabled
            && !appSettings.disableHDRRendering
            && !EDRDisplay.lacksHeadroom
    }

    /// Output color space for the `CIContext.createCGImage` conversion
    /// path. Extended-linear Display P3 when HDR is live (so headroom
    /// survives into SwiftUI); otherwise the user-chosen preview color
    /// space (Display P3 or sRGB), which clamps to SDR.
    private func previewOutputColorSpace() -> CGColorSpace {
        if isCanvasHDR {
            return CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
                ?? appSettings.previewColorSpace.cgColorSpace
        }
        return appSettings.previewColorSpace.cgColorSpace
    }

    /// Enqueues the current document snapshot for processing and fires
    /// `onPipelineInvalidate` so the HQ overlay drops (its source
    /// snapshot has been superseded).
    ///
    /// HDR is force-disabled when the user opted out
    /// (`appSettings.disableHDRRendering`) OR the display lacks usable
    /// EDR headroom — the second guard prevents HDR-flagged renders
    /// from looking broken on SDR-only screens. See Apple's *Determining
    /// support for EDR values* sample.
    func enqueueCurrentSnapshot() {
        // Write the focused layer's in-flight buffer edits back into the owned
        // stack first — *before* the coordinator guard — so `document.photoEdit`
        // / `document.layers` stay faithful for persistence and undo even in the
        // no-pipeline window (between install and the first
        // `startProcessingPipeline`). A no-op when the focused snapshot already
        // equals the buffer, so undo granularity is preserved.
        document.commitFocusedEdits()
        guard let coordinator else { return }

        // App-wide render overrides (the HDR gate + the HSL implementation) apply
        // to *every* layer's snapshot — they are global render settings, not
        // per-layer edits. Injecting them here lets Pipeline Settings changes and
        // the SDR-headroom gate take effect on the next enqueue.
        let disableHDR = appSettings.disableHDRRendering || EDRDisplay.lacksHeadroom
        let hslImplementation = appSettings.hslImplementation
        var stack = document.layers
        for index in stack.indices {
            if disableHDR { stack[index].snapshot.hdrEnabled = false }
            stack[index].snapshot.hslImplementation = hslImplementation
        }

        isProcessing = true
        onPipelineInvalidate?()
        // Thread the whole generic stack (atomically, through the coordinator's
        // latest-wins stream). The executor runs each layer's full chain and
        // composites; the **base** snapshot drives the terminal frame stage. A
        // lone base layer at fast-path controls renders exactly today's flat
        // chain (byte-identical).
        let baseSnapshot = stack.first?.snapshot ?? document.photoEdit.snapshot
        coordinator.enqueue(baseSnapshot, layers: stack)
    }

    /// Pass-through entry point used by intent methods (e.g.
    /// `AdjustmentPresenter`) and the RAW-fallback path in
    /// `scheduleCurrentRAWRedecode`. Coalescing happens downstream at
    /// `ProcessingCoordinator.editStream`'s `.bufferingNewest(1)` so no
    /// debounce is needed here.
    func scheduleSnapshotEnqueue() {
        enqueueCurrentSnapshot()
    }

    /// Wired into `ProcessingCoordinator.onRenderError` *and*
    /// `onNoWorkNeeded`. `isProcessing` is set true at enqueue and reset in
    /// the conversion loop once a frame arrives; a render that throws — or a
    /// duplicate enqueue that produces no new frame — would otherwise latch
    /// the flag true and the UI spinner never clears.
    private func handleRenderFailure() {
        isProcessing = false
    }

    // MARK: - Before/after baseline

    /// Renders the current document against `document.baselineSnapshot`
    /// once and caches the result in `baselineProcessedImage` so the
    /// `EditorViewMode.showingBefore` toggle is free.
    ///
    /// Cheap for the common case: the baseline snapshot is load-time
    /// neutral so every effect reports `isActive == false` and
    /// `ImagePipeline.process` short-circuits to the source CIImage —
    /// no Metal work, only the RGBA16F `createCGImage` conversion.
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
        // Freeze the depth payload before crossing the detached-task
        // boundary. Nil between install and depth-load completion is
        // fine: depth-aware effects no-op and the baseline is by
        // definition a neutral render.
        let depthData = currentDepthData
        let nativePreviewTexture = document.nativePreviewTexture

        baselineRenderTask = taskProvider.task(role: .work) { [weak self] in
            let cgImage: CGImage? = await Task.detached(priority: .utility) {
                do {
                    let rendered: CIImage
                    if let nativePreviewTexture {
                        rendered = try await pipeline.process(
                            inputTexture: nativePreviewTexture.texture,
                            snapshot: baseline,
                            depthData: depthData
                        )
                    } else {
                        rendered = try await pipeline.process(
                            image: sourceImage,
                            snapshot: baseline,
                            depthData: depthData
                        )
                    }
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

    /// Installs a freshly-loaded payload: flushes any pending commit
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
        // Capture before constructing the document — `ImageDocument`
        // does not retain `assetData`, so we hand bytes directly to the
        // depth loader and let ARC drop them once the load completes.
        let assetData = payload.assetData
        document = ImageDocument(payload: payload)
        activePhotoID = payload.persistentID
        loadDepthDataForCurrentDocument(assetData: assetData)
        await restorePersistedEditIfAvailable()
        startProcessingPipeline()
        scheduleBaselineRender()
        // Prefer the native RAW engine for the baseline render too, not
        // just the first slider move. Runs async after the thumbnail is
        // already on screen; graceful CIRAWFilter fallback is preserved.
        // No-ops for non-RAW and compatibility-only RAW documents.
        scheduleBaselineNativeRAWAttempt()

        onDocumentInstalled?(document.photoEdit)
    }

    /// Kicks off the lazy depth load for the active document.
    ///
    /// `DepthSource` keys on `UUID`; the editor identifies documents by
    /// stable `String` `persistentID`. We derive a deterministic UUID
    /// by hashing the string so repeat visits across launches hit the
    /// same cache slot.
    ///
    /// With `assetData` we go through `DepthSource.loadDepth(persistentID:data:)`
    /// which decodes the auxiliary planes directly from the bytes,
    /// bypassing the closure-based `depth(for:)` resolver. Without
    /// bytes (test fixtures, previews) the closure resolver's live
    /// witness returns nil for every ID, so we skip the load entirely.
    ///
    /// If the result has no usable matte AND
    /// `appSettings.allowDepthAIFallback` is on, `DepthFallback.synthesizeMatte`
    /// runs once on a background task and the result is stuffed into
    /// the matte slot — captured and synthesised mattes read identically
    /// from downstream effects.
    private func loadDepthDataForCurrentDocument(assetData: Data?) {
        depthLoadTask?.cancel()
        currentDepthData = nil

        let persistentID = document.asset.persistentID
        guard persistentID != PhotoAsset.empty.persistentID else { return }
        guard let assetData else { return }

        let documentUUID = Self.uuid(for: persistentID)
        let source = depthSource
        let fallback = depthFallback
        let allowAIFallback = appSettings.allowDepthAIFallback
        // Snapshot the shared context on the main actor — the static is
        // main-actor-isolated, so the detached rasterization below must
        // capture a local (mirrors `scheduleBaselineRender`).
        let renderContext = Self.renderContext
        // The preview CIImage is the smaller of the two and Vision
        // works on the SDR pixel grid, so colour fidelity doesn't
        // matter — smaller input keeps the synth fast.
        let candidateCIImage = document.previewImage ?? document.originalImage
        depthLoadTask = taskProvider.task(role: .work) { [weak self] in
            let resolved = try? await source.loadDepth(
                persistentID: documentUUID, data: assetData
            )

            // Resolve → (optionally) synthesize off the main actor. Both the
            // full-preview-resolution CIImage→CGImage rasterization and the
            // Vision matte synthesis are heavy, and this task inherits
            // @MainActor via the TaskProvider contract — without the detach
            // they block the UI. Mirrors the sibling heavy renders wrapped
            // in `Task.detached` at `scheduleBaselineRender` and the
            // conversion loop.
            let finalDepth: DepthData? = await Task.detached(priority: .utility) {
                if let resolved, resolved.disparity != nil || resolved.matte != nil {
                    return resolved
                }
                guard allowAIFallback, let candidateCIImage,
                    let cgImage = renderContext.createCGImage(
                        candidateCIImage,
                        from: candidateCIImage.extent
                    )
                else {
                    return resolved
                }
                guard let synthesized = try? await fallback.synthesizeMatte(from: cgImage) else {
                    return resolved
                }
                return DepthData(
                    disparity: nil,
                    matte: synthesized,
                    hair: nil,
                    glasses: nil,
                    sky: nil
                )
            }.value

            guard let self, !Task.isCancelled else { return }
            // Bail if a new install superseded us while awaiting.
            guard self.document.asset.persistentID == persistentID else { return }
            self.currentDepthData = finalDepth
            // Hand to the live coordinator so the next snapshot
            // processed sees the depth. HQ overlay + baseline render
            // capture `currentDepthData` themselves, so they pick up
            // on their next invocation.
            self.coordinator?.setDepthData(finalDepth)
            // Force a re-enqueue so the depth takes effect immediately
            // instead of waiting for the next slider tick.
            self.enqueueCurrentSnapshot()
        }
    }

    /// Stable `String → UUID` derivation via SHA-256 of the UTF-8
    /// bytes, truncated to 16 bytes. Fully determined by the input
    /// (no per-process salt) so repeat visits across launches hit the
    /// same `DepthSource` cache slot.
    private nonisolated static func uuid(for persistentID: String) -> UUID {
        let digest = SHA256.hash(data: Data(persistentID.utf8))
        var bytes = [UInt8](digest.prefix(16))
        // RFC-4122 v5-style variant/version bits so the value is a
        // well-formed UUID, not just a raw hash. `DepthSource` treats
        // UUID as opaque, but well-formed values stay debuggable.
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3],
                bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11],
                bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }

    /// Drops the active photo: cancels the running pipeline, clears the
    /// document, nils `processedImage`. Leaves edit badges intact.
    func clearActivePhoto() {
        activePhotoID = nil
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        // Cancel the CGImage-conversion loop too: it owns the
        // `processedImage` write, so leaving it running lets an in-flight
        // frame land on the cleared canvas (the guard in the loop only
        // fires once this task is actually cancelled).
        conversionTask?.cancel()
        // Cancel the RAW-decode / baseline-native attempt too: it is now
        // spawned eagerly on every RAW open, so a drop-to-empty must not
        // leave it running a demosaic against the torn-down document.
        rawDecodeTask?.cancel()
        baselineRenderTask?.cancel()
        depthLoadTask?.cancel()
        currentDepthData = nil
        previewCanvasPixelSize = .zero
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
        // Reset the layer axis too: collapse the stack to a single neutral base
        // layer carrying the baseline snapshot (design invariant: always ≥ 1
        // layer). Without this a multi-layer stack would survive the reset.
        document.resetToBaseLayer()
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

    /// Applies a history entry (undo / redo) to the document: restores the
    /// flat parameters from `edit.snapshot` **and** reinstates the owned effect
    /// stack from `edit.layers`, so undo/redo round-trips the layer axis
    /// atomically with the snapshot (design §7). The owning orchestrator must
    /// hold the undo-history guard so the resulting re-render doesn't push a new
    /// history entry.
    func applyHistorySnapshot(_ edit: PhotoEdit) {
        rawDecodeTask?.cancel()
        isEditingRAWAdjustment = false

        let snapshot = edit.snapshot
        edit.apply(to: document.parameters)
        // Reinstate the exact stored generic stack (a legacy nil migrates to a
        // single base layer carrying the restored snapshot — byte-identical to
        // the flat chain). `setLayers` refocuses the base, and `edit.apply`
        // above loaded the base snapshot into the buffer, so focus and buffer
        // stay consistent after the restore.
        document.setLayers(edit.migratedBaseStack())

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

    /// Routes the rendered-parameter / RAW-parameter path. For RAW
    /// documents the RAW settings are rebuilt and a debounced redecode
    /// is scheduled; otherwise falls through to the normal pipeline
    /// enqueue.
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

    /// Debounced RAW redecode. Waits `delayMilliseconds` for slider
    /// changes to settle, redecodes with the requested quality, then
    /// restarts the pipeline. When a non-draft decode lands fires
    /// `onNonDraftCommitted` so the orchestrator can commit the
    /// settled snapshot to history.
    func scheduleRAWRedecode(
        draft: Bool,
        delayMilliseconds: Int,
        onNonDraftCommitted: (@MainActor () -> Void)? = nil
    ) {
        rawDecodeTask?.cancel()
        // Capture the clock before the `[weak self]` closure — the
        // debounce sleep must not depend on `self` surviving the wait.
        let clock = self.clock
        rawDecodeTask = taskProvider.task(role: .work) { [weak self] in
            if delayMilliseconds > 0 {
                try? await clock.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard let self, !Task.isCancelled else { return }
            let nativeAttempt = await self.renderNativeRAWPreviewIfPossible()
            guard !Task.isCancelled else { return }
            switch nativeAttempt {
                case .rendered:
                    break
                case .compatibilityAllowed:
                    self.document.redecodeRAW(draft: draft)
                case .nativeRequiredFailure(let message):
                    self.isProcessing = false
                    self.onNativeRAWEngineFailure?(message)
                    return
                case .cancelled:
                    return
            }
            self.startProcessingPipeline()
            if !draft {
                // Non-draft only: the new decode replaced `previewImage`
                // so the cached baseline is stale. Skipped during draft
                // (slider scrub) since the user isn't viewing before/after.
                self.scheduleBaselineRender()
                onNonDraftCommitted?()
            }
        }
    }

    /// Baseline-open native attempt: makes the from-scratch native RAW
    /// engine the DEFAULT preview render. After a RAW document installs
    /// and its embedded-thumbnail first pixel is already on screen, this
    /// tries the native engine and — on success — swaps the canvas from
    /// the thumbnail / CIRAWFilter render to the native render.
    ///
    /// Without this, a freshly-opened RAW only reached the native engine
    /// on the first slider move (`scheduleRAWRedecode`); the baseline now
    /// attempts native too.
    ///
    /// First-pixel latency is unchanged: the thumbnail is already
    /// showing, and this runs on its own `.work` task, swapping in
    /// progressively when the demosaic completes.
    ///
    /// - No-ops for non-RAW documents and for RAW files that stay on the
    ///   compatibility decoder (`nativeRAWSource == nil`) — no task is
    ///   even spawned.
    /// - `.compatibilityAllowed` (proprietary edit or unmodelable file,
    ///   `forceNativeRAWEngine == false`) is a graceful no-op: the
    ///   CIRAWFilter / thumbnail render already on screen is left as-is,
    ///   with no redecode and no error.
    /// - Shares the `rawDecodeTask` handle with `scheduleRAWRedecode`, so
    ///   a slider-driven redecode scheduled right after open cancels this
    ///   attempt (and vice-versa) — cancel-latest-wins, never a double
    ///   render or a race between the two native paths.
    func scheduleBaselineNativeRAWAttempt() {
        guard document.hasRAWData, document.nativeRAWSource != nil else { return }

        rawDecodeTask?.cancel()
        rawDecodeTask = taskProvider.task(role: .work) { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let attempt = await self.renderNativeRAWPreviewIfPossible()
            guard !Task.isCancelled else { return }
            switch attempt {
                case .rendered:
                    // The native texture is installed. Restart the pipeline
                    // so the coordinator consumes it (thumbnail → native),
                    // and refresh the cached before/after baseline so the
                    // "before" view matches the new native source.
                    self.startProcessingPipeline()
                    self.scheduleBaselineRender()
                case .compatibilityAllowed:
                    // Graceful fallback: leave the thumbnail / CIRAWFilter
                    // render already on screen untouched. No redecode, no
                    // pipeline restart, no error.
                    break
                case .nativeRequiredFailure(let message):
                    // Only reachable under `forceNativeRAWEngine == true`,
                    // which this path never sets. Preserve the strict-mode
                    // contract so the presenter can surface the failure.
                    self.isProcessing = false
                    self.onNativeRAWEngineFailure?(message)
                case .cancelled:
                    break
            }
        }
    }

    /// Records the actual drawable size so native RAW preview work scales at
    /// demosaic time rather than producing a larger intermediate for SwiftUI.
    func updatePreviewCanvasPixelSize(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return
        }
        let newSize = CGSize(
            width: max(1, size.width.rounded()),
            height: max(1, size.height.rounded())
        )
        guard newSize != previewCanvasPixelSize else { return }
        previewCanvasPixelSize = newSize

        // Once native RAW is authoritative, rotations, split-view changes, and
        // fullscreen transitions re-run demosaic at the new drawable size.
        if document.nativePreviewTexture != nil {
            scheduleRAWRedecode(draft: false, delayMilliseconds: 50)
        }
    }

    private enum NativeRAWPreviewAttempt {
        case rendered
        case compatibilityAllowed
        case nativeRequiredFailure(String)
        case cancelled
    }

    private func renderNativeRAWPreviewIfPossible() async -> NativeRAWPreviewAttempt {
        let isRequired = appSettings.forceNativeRAWEngine
        guard let source = document.nativeRAWSource else {
            return isRequired
                ? .nativeRequiredFailure(
                    "The Luce RAW engine is required, but this file is not supported natively."
                )
                : .compatibilityAllowed
        }
        // ProRAW processing on/off is now honored natively: `buildRAWSettings` zeroes boost
        // and disables gamut mapping when the toggle is off, so the native engine renders a
        // neutral develop rather than bailing to the compatibility decoder.
        let plan = RAWRenderRouter.plan(
            for: document.rawSettings,
            supportsNativeWhiteBalance: source.supportsNativeWhiteBalance
        )
        guard plan.canRenderNatively else {
            return isRequired
                ? .nativeRequiredFailure(
                    "The Luce RAW engine does not yet support the active adjustments: \(plan.unsupportedFeatures.map(\.rawValue).joined(separator: ", "))."
                )
                : .compatibilityAllowed
        }

        let fallbackExtent = document.previewImage?.extent ?? .zero
        let canvas =
            previewCanvasPixelSize.width > 0 && previewCanvasPixelSize.height > 0
            ? previewCanvasPixelSize
            : fallbackExtent.size
        guard canvas.width > 0, canvas.height > 0 else { return .cancelled }

        do {
            let texture = try await RAWRenderRouter.shared.renderPreview(
                source,
                canvasWidth: canvas.width,
                canvasHeight: canvas.height,
                settings: document.rawSettings
            )
            try Task.checkCancellation()
            document.installNativePreviewTexture(
                texture,
                synchronizesCompatibilityRecipe: !isRequired
            )
            return .rendered
        } catch is CancellationError {
            return .cancelled
        } catch {
            if isRequired {
                return .nativeRequiredFailure(
                    "The Luce RAW engine could not render this preview: \(error.localizedDescription)"
                )
            }
            print("[EditorSession] Native RAW preview fallback: \(error)")
            return .compatibilityAllowed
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
        // Apply the enabled-mask so bypassed RAW sliders collapse to
        // their neutral values before CIRAWFilter parameters are derived.
        let snapshot = rawSnapshot.masked()
        var settings = RAWDevelopSettings(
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
        // "ProRAW Processing" off strips Apple's ProRAW look (boost + gamut mapping) so the
        // native engine renders a neutral develop instead of falling back to the compatibility
        // decoder. Mirrors the CIRAWFilter path (RAWProcessor.loadRAWImage: boostAmount 0, gamut
        // disabled). `proRAWEnabled` defaults true and is only user-togglable for ProRAW files.
        if !snapshot.proRAWEnabled {
            settings.boostAmount = 0
            settings.gamutMappingEnabled = false
        }
        return settings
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

        let clock = self.clock
        persistenceTask = taskProvider.task(role: .work) { [photoEditStore] in
            if delayMilliseconds > 0 {
                try? await clock.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard !Task.isCancelled else { return }
            try? await photoEditStore.save(edit, for: persistentID)
        }
    }

    /// Cancels any pending persistence task. Used during photo-switch
    /// so the orchestrator can force-commit without the debounce delay.
    func cancelPendingPersistence() {
        persistenceTask?.cancel()
        persistenceTask = nil
    }

    /// Waits for any in-flight persistence write to complete. Called
    /// before swapping the document so the outgoing photo's edit
    /// lands on disk first.
    func awaitPendingPersistence() async {
        guard let task = persistenceTask else { return }
        await task.value
    }

    /// Flushes any pending edit persistence for the current document:
    /// cancels the debounce, runs `commitAndPersist` so the caller can
    /// push a final history entry, then awaits any freshly-scheduled
    /// persistence task.
    ///
    /// `commitAndPersist` calls back into the owning presenter to run
    /// `undoController.commit(...)`, which schedules
    /// `session.schedulePersistence()`.
    func flushPendingEditPersistence(
        commitAndPersist: (@MainActor () -> Void)? = nil
    ) async {
        guard document.asset.persistentID != PhotoAsset.empty.persistentID else { return }

        cancelPendingPersistence()
        commitAndPersist?()
        await awaitPendingPersistence()
    }

    /// Mid-swap overload for `install(payload:)`. The orchestrator has
    /// no chance to wire a commit callback here, so we just drain.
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
        // Migrate the owned stack from the saved edit: use its persisted
        // `layers`, or synthesize the default stack for a legacy nil-layers
        // edit (design §3.3 / §6). A migrated legacy edit therefore renders
        // byte-identically to the pre-slice flat chain.
        document.migrateLayers(from: savedEdit.layers)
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
