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
    // MARK: - Streams

    /// UI -> coordinator: latest-wins buffering.
    let editContinuation: AsyncStream<EditSnapshot>.Continuation
    private let editStream: AsyncStream<EditSnapshot>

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

    // MARK: - Initialization

    init(
        effects: ContiguousArray<AnyImageEffect>,
        metal: MetalContext? = nil,
        frames: ContiguousArray<AnyFrame> = ImagePipeline.defaultFrames(),
        onRenderError: (@Sendable (any Error) async -> Void)? = nil
    ) {
        self.effects = effects
        self.frames = frames
        self.onRenderError = onRenderError
        if let metal {
            self.metal = metal
        } else {
            @Dependency(\.metalContext) var metalContext
            self.metal = metalContext
        }

        // Edit stream — buffers only the newest snapshot, dropping stale ones
        (self.editStream, self.editContinuation) = AsyncStream.makeStream(
            of: EditSnapshot.self,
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

        for await rawSnapshot in editStream {
            // `masked()` before dedup so toggling bypass on a slider
            // already at its neutral value produces no render churn and
            // effects consume a fully-effective snapshot.
            let snapshot = rawSnapshot.masked()

            // Deduplicate: skip if identical to last processed snapshot
            let isDuplicate = lastProcessedSnapshot.withLock { last in
                if last == snapshot { return true }
                last = snapshot
                return false
            }
            if isDuplicate { continue }

            do {
                let result = try await processSnapshot(
                    snapshot,
                    image: sourceImage,
                    cachedInput: inputTexture,
                    textureIsAuthoritative: sourceTexture != nil
                )
                renderContinuation.yield(result)
            } catch {
                print("[ProcessingCoordinator] Pipeline error: \(error)")
                // Surface the failure so the owner can clear any "processing"
                // state — no frame will reach `renderStream` to do it.
                await onRenderError?(error)
            }
        }
    }

    /// Non-blocking enqueue.
    func enqueue(_ snapshot: EditSnapshot) {
        editContinuation.yield(snapshot)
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

    /// Run every active effect against the snapshot.
    private func processSnapshot(
        _ snapshot: EditSnapshot,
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
        let width = inputTexture.width
        let height = inputTexture.height

        let commandBuffer = try metal.makeCommandBuffer()

        // Capacity mirrors `ImagePipeline.heapCapacity` (worst-case
        // live set). Allocator falls back to direct `makeTexture` when
        // the heap is unavailable.
        let heap = metal.makeHeap(width: width, height: height, capacity: 8)
        let allocator = HeapTextureAllocator(
            metal: metal, heap: heap, width: width, height: height
        )

        let depthData = currentDepthData.withLock { $0 }
        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: width,
            height: height,
            imageDiagonal: sqrtf(Float(width * width + height * height)),
            allocator: allocator,
            depthData: depthData
        )

        var current = inputTexture

        for effect in effects {
            guard effect.isActive(for: snapshot) else { continue }
            current = try effect.apply(input: current, snapshot: snapshot, context: context)
            // Consumed intermediates become aliasable for the next
            // effect's allocations.
            allocator.releaseAll(except: current)
        }

        // Frames composite onto the same command buffer but skip the
        // allocator: their output textures are larger than the input (the
        // heap is sized to input dims), and each frame emits a fresh
        // larger texture the heap couldn't alias anyway. Mirrors
        // `ImagePipeline.processMasked` so the live canvas renders frames
        // identically to export and the HQ overlay (WYSIWYG parity).
        for frame in frames {
            guard frame.isActive(for: snapshot) else { continue }
            current = try frame.apply(input: current, snapshot: snapshot, context: context)
        }

        try await metal.commitAndWait(commandBuffer)

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }
}
