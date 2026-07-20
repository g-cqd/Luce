import CoreImage
import Dependence
import Metal
import Synchronization

/// Coordinates the edit → process → render pipeline using non-blocking async streams.
///
/// ## Architecture
///
/// ```
/// UI thread                Processing thread           Render thread
/// ─────────               ──────────────────          ─────────────
/// parameter change ──→ editStream ──→ process() ──→ renderStream ──→ CGImage
///                    [bufferingNewest(1)]           [bufferingNewest(1)]
/// ```
///
/// - **Edit stream**: `AsyncStream<EditSnapshot>` with `.bufferingNewest(1)`.
///   Rapid slider drags coalesce automatically — only the most recent snapshot survives.
/// - **Render stream**: `AsyncStream<CIImage>` with `.bufferingNewest(1)`.
///   If the UI can't keep up with GPU output, stale frames are dropped.
/// - **No blocking**: GPU work uses `addCompletedHandler` instead of `waitUntilCompleted`.
/// - **Cancellation**: Dropping the coordinator cancels all in-flight work.
nonisolated final class ProcessingCoordinator: Sendable {
    // MARK: - Render request

    /// One unit of render work: the flat `snapshot` plus the ordered effect
    /// `layers` to run it through (design `Docs/Design/EffectLayerSystem.md`,
    /// §4.2). Carrying both **atomically** through the latest-wins edit stream
    /// is what keeps the rendered stack in lockstep with the rendered snapshot —
    /// `bufferingNewest(1)` can only ever drop a *pair*, never split one — so no
    /// flat↔stack desync is possible.
    ///
    ///   - `layers == nil` → run the legacy flat `effects` chain unchanged
    ///     (direct-construction / test call sites, and any caller with no stack).
    ///   - `layers != nil` → run the ordered `[EffectLayer]` via
    ///     ``PipelineExecutor``'s byte-identical fast path.
    struct RenderRequest: Sendable {
        let snapshot: EditSnapshot
        let layers: [EffectLayer]?
    }

    // MARK: - Streams

    /// UI -> coordinator: latest-wins buffering.
    private let editContinuation: AsyncStream<RenderRequest>.Continuation
    private let editStream: AsyncStream<RenderRequest>

    /// Coordinator -> UI: latest-wins buffering.
    let renderStream: AsyncStream<CIImage>
    private let renderContinuation: AsyncStream<CIImage>.Continuation

    // MARK: - State

    /// The last snapshot that was processed, for deduplication.
    private let lastProcessedSnapshot = Mutex<EditSnapshot?>(nil)

    /// Depth/matte payload threaded into every snapshot processed from
    /// `editStream`. `nil` until `EditorSession.setDepthData(_:)` lands
    /// the per-document depth load (possibly including an AI matte from
    /// `DepthFallback`). `Mutex`-guarded so a late completion never
    /// races the in-flight render.
    private let currentDepthData = Mutex<DepthData?>(nil)

    // MARK: - Pipeline

    private let effects: ContiguousArray<AnyImageEffect>
    /// Frame primitives (Polaroid border, sprocket holes) run after the
    /// effect chain and extend the output canvas past the input, so they
    /// bypass the input-sized heap allocator. Mirrors `ImagePipeline`'s
    /// separate `frames` stage so the live canvas matches export and the
    /// HQ overlay.
    private let frames: ContiguousArray<AnyFrame>
    private let metal: MetalContext

    /// Fired (off the main actor) when `processSnapshot` throws. The success
    /// path clears the owner's "processing" UI flag when a frame reaches the
    /// render stream; on failure no frame arrives, so the owner wires this to
    /// reset that flag and avoid a permanently-stuck spinner. `nil` for the
    /// direct-construction / test call sites that don't observe failures.
    private let onRenderError: (@Sendable (any Error) async -> Void)?

    /// Fired (off the main actor) when an enqueued snapshot is skipped as a
    /// duplicate of the frame already on screen. `enqueue` callers set the
    /// owner's "processing" flag optimistically at enqueue time, but a no-op
    /// enqueue produces no frame to clear it — so the owner wires this to
    /// reset the flag and stop the spinner latching. `nil` for the
    /// direct-construction / test call sites.
    private let onNoWorkNeeded: (@Sendable () async -> Void)?

    // MARK: - Initialization

    init(
        effects: ContiguousArray<AnyImageEffect>,
        metal: MetalContext? = nil,
        frames: ContiguousArray<AnyFrame> = ImagePipeline.defaultFrames(),
        onRenderError: (@Sendable (any Error) async -> Void)? = nil,
        onNoWorkNeeded: (@Sendable () async -> Void)? = nil
    ) {
        self.effects = effects
        self.frames = frames
        self.onRenderError = onRenderError
        self.onNoWorkNeeded = onNoWorkNeeded
        if let metal {
            self.metal = metal
        } else {
            @Dependency(\.metalContext) var metalContext
            self.metal = metalContext
        }

        // Edit stream — buffers only the newest request, dropping stale ones
        (self.editStream, self.editContinuation) = AsyncStream.makeStream(
            of: RenderRequest.self,
            bufferingPolicy: .bufferingNewest(1))

        // Render stream — buffers only the newest frame
        (self.renderStream, self.renderContinuation) = AsyncStream.makeStream(
            of: CIImage.self,
            bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: - Processing Loop

    /// Drives the edit -> render loop. Call once; runs until the
    /// coordinator is deallocated. Deduplicates identical consecutive
    /// snapshots.
    func start(
        with sourceImage: CIImage,
        inputTexture sourceTexture: SendableMetalTexture? = nil
    ) async {
        // Hoist the source-texture upload out of the per-snapshot loop:
        // a preview-sized RGBA16F (~32 MB at 2048 px) plus an extra
        // command buffer per slider frame is the dominant scrub cost,
        // and the source pixels never change between snapshots.
        let inputTexture: MTLTexture?
        if let sourceTexture {
            inputTexture = sourceTexture.texture
        } else {
            do {
                inputTexture = try await metal.makeTexture(from: sourceImage)
            } catch {
                print("[ProcessingCoordinator] Failed to upload source texture: \(error)")
                inputTexture = nil
            }
        }

        for await request in editStream {
            // `masked()` before dedup so toggling bypass on a slider
            // already at its neutral value produces no render churn and
            // effects consume a fully-effective snapshot.
            let snapshot = request.snapshot.masked()
            let layers = request.layers

            // Deduplicate against the last snapshot that actually reached
            // the render stream. Compare only — do NOT advance the memory
            // here. Advancing eagerly (before the frame is produced) is a
            // latent bug: a render that then throws (transient GPU failure)
            // or whose downstream conversion is cancelled yields no frame,
            // yet the memory would record this snapshot as "processed" — so
            // the settled, identical re-enqueue is skipped as a duplicate
            // and the canvas never updates until a *distinct* value nudges
            // it. That is the "touch the slider twice to see the change" bug.
            let isDuplicate = lastProcessedSnapshot.withLock { $0 == snapshot }
            if isDuplicate {
                // The identical frame is already on screen. Clear the owner's
                // optimistic "processing" flag so a no-op enqueue can't latch
                // the spinner.
                await onNoWorkNeeded?()
                continue
            }

            do {
                let result = try await processSnapshot(
                    snapshot,
                    layers: layers,
                    image: sourceImage,
                    cachedInput: inputTexture,
                    textureIsAuthoritative: sourceTexture != nil
                )
                // Commit the dedup memory only now that a frame is on its way
                // to the UI, so a failed / cancelled render leaves the settled
                // value eligible to re-render on the next identical enqueue.
                lastProcessedSnapshot.withLock { $0 = snapshot }
                renderContinuation.yield(result)
            } catch {
                print("[ProcessingCoordinator] Pipeline error: \(error)")
                // Surface the failure so the owner can clear any "processing"
                // state — no frame will reach `renderStream` to do it. The
                // dedup memory is intentionally NOT advanced, so re-enqueuing
                // the same snapshot retries rather than silently skips.
                await onRenderError?(error)
            }
        }
    }

    /// Non-blocking enqueue of a snapshot with no layer stack — runs the
    /// legacy flat `effects` chain. Used by the direct-construction / test call
    /// sites (and any caller that has no owned stack).
    func enqueue(_ snapshot: EditSnapshot) {
        editContinuation.yield(RenderRequest(snapshot: snapshot, layers: nil))
    }

    /// Non-blocking enqueue of a snapshot together with the ordered effect
    /// `layers` to render it through (design §4.2). The pair travels atomically
    /// through the latest-wins stream, so the rendered stack can never lag the
    /// rendered snapshot. `layers == nil` falls back to the flat chain.
    func enqueue(_ snapshot: EditSnapshot, layers: [EffectLayer]?) {
        editContinuation.yield(RenderRequest(snapshot: snapshot, layers: layers))
    }

    /// Updates the depth payload for subsequent renders. Nil clears
    /// the slot so depth-aware effects no-op.
    ///
    /// Also clears dedup memory: depth is a render input, so the same
    /// `EditSnapshot` against new depth must re-render. Without this,
    /// the caller's mandatory re-enqueue would be swallowed by
    /// snapshot-equality dedup and the new payload would only surface
    /// on the next slider tick.
    func setDepthData(_ depth: DepthData?) {
        currentDepthData.withLock { $0 = depth }
        lastProcessedSnapshot.withLock { $0 = nil }
    }

    /// Stop the processing loop.
    func stop() {
        editContinuation.finish()
        renderContinuation.finish()
    }

    // MARK: - Pipeline Execution

    /// Run every active effect against the snapshot. When `layers` is non-nil
    /// the ordered `[EffectLayer]` stack drives the render (the document-owned
    /// stack, threaded from `EditorSession`); otherwise the flat `effects`
    /// chain does. Both re-gate by each effect's own `isActive`, so the default
    /// stack renders byte-identically to the flat chain.
    private func processSnapshot(
        _ snapshot: EditSnapshot,
        layers: [EffectLayer]?,
        image: CIImage,
        cachedInput: MTLTexture?,
        textureIsAuthoritative: Bool
    ) async throws -> CIImage {
        // Identity-snapshot fast path (just-loaded photo, no slider
        // moves yet): hand back the source CIImage so the UI has
        // something to render without paying for any GPU work. A frame
        // with no active effect must NOT take this path — it still needs
        // to composite its border — so the check spans effects and frames.
        let hasActiveEffect = effects.contains { $0.isActive(for: snapshot) }
        let hasActiveFrame = frames.contains { $0.isActive(for: snapshot) }
        if !hasActiveEffect && !hasActiveFrame {
            if textureIsAuthoritative, let cachedInput,
                let textureImage = metal.makeCIImage(from: cachedInput)
            {
                return textureImage
            }
            return image
        }

        // Reuse the pipeline-scoped texture from `start(with:)`; only
        // re-upload when the cache is missing (initial upload failed).
        let inputTexture: MTLTexture
        if let cachedInput {
            inputTexture = cachedInput
        } else {
            inputTexture = try await metal.makeTexture(from: image)
        }

        // Depth is a render input; read the latest payload under lock and
        // thread it into the shared executor (the pipeline threads its own
        // depth in through `process(...)`).
        let depthData = currentDepthData.withLock { $0 }

        // The effect/frame execution loop is shared with
        // `ImagePipeline.processMasked` via `PipelineExecutor.run`, so the
        // live canvas renders identically to export and the HQ overlay
        // (WYSIWYG parity): same effect order, same allocator lifecycle,
        // same single command buffer, same terminal frame stage, same
        // error handling. The coordinator always renders at the input's
        // own diagonal (`referenceDiagonal` nil) and pools at the shared
        // `heapCapacity`.
        return try await PipelineExecutor.run(
            inputTexture: inputTexture,
            snapshot: snapshot,
            effects: effects,
            frames: frames,
            metal: metal,
            depthData: depthData,
            layers: layers
        )
    }
}
