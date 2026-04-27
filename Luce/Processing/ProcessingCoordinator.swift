import CoreImage
import Dependencies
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
final class ProcessingCoordinator: Sendable {

    // MARK: - Streams

    /// Send edit snapshots here from the UI. Latest-wins buffering.
    let editContinuation: AsyncStream<EditSnapshot>.Continuation
    private let editStream: AsyncStream<EditSnapshot>

    /// Consume rendered frames here for display. Latest-wins buffering.
    let renderStream: AsyncStream<CIImage>
    private let renderContinuation: AsyncStream<CIImage>.Continuation

    // MARK: - State

    /// The current processing state, readable from any thread without blocking.
    let isProcessing = Atomic<Bool>(false)

    /// The last snapshot that was processed, for deduplication.
    private let lastProcessedSnapshot = Mutex<EditSnapshot?>(nil)

    // MARK: - Pipeline

    private let effects: ContiguousArray<AnyImageEffect>
    private let metal: MetalContext

    // MARK: - Initialization

    init(effects: ContiguousArray<AnyImageEffect>, metal: MetalContext? = nil) {
        self.effects = effects
        if let metal {
            self.metal = metal
        } else {
            @Dependency(MetalContext.self) var metalContext
            self.metal = metalContext
        }

        // Edit stream — buffers only the newest snapshot, dropping stale ones
        var editCont: AsyncStream<EditSnapshot>.Continuation!
        self.editStream = AsyncStream(bufferingPolicy: .bufferingNewest(1)) { editCont = $0 }
        self.editContinuation = editCont

        // Render stream — buffers only the newest frame
        var renderCont: AsyncStream<CIImage>.Continuation!
        self.renderStream = AsyncStream(bufferingPolicy: .bufferingNewest(1)) { renderCont = $0 }
        self.renderContinuation = renderCont
    }

    // MARK: - Processing Loop

    /// Starts the processing loop. Call once; runs until the coordinator is deallocated.
    ///
    /// Consumes snapshots from the edit stream, runs the effect pipeline,
    /// and yields results to the render stream. Automatically deduplicates
    /// identical consecutive snapshots.
    func start(with sourceImage: CIImage) async {
        // Materialize the source texture once for the life of this pipeline
        // session. Previously `processSnapshot` re-materialized it from the
        // CIImage on every snapshot, allocating a fresh preview-sized MTLTexture
        // (~32 MB RGBA16F at 2048px) plus an extra committed command buffer per
        // slider frame. The source pixels never change between snapshots, so the
        // upload is hoisted here and reused.
        let inputTexture: MTLTexture?
        do {
            inputTexture = try await metal.makeTexture(from: sourceImage)
        } catch {
            print("[ProcessingCoordinator] Failed to upload source texture: \(error)")
            inputTexture = nil
        }

        for await rawSnapshot in editStream {
            // Collapse bypassed parameters (F4 enabled-mask) to their
            // neutral values *before* dedup. This way, toggling bypass on
            // a slider that's already at its neutral produces no render
            // churn, and effects consume a fully-effective snapshot
            // without mask awareness.
            let snapshot = rawSnapshot.masked()

            // Deduplicate: skip if identical to last processed snapshot
            let isDuplicate = lastProcessedSnapshot.withLock { last in
                if last == snapshot { return true }
                last = snapshot
                return false
            }
            if isDuplicate { continue }

            isProcessing.store(true, ordering: .releasing)

            do {
                let result = try await processSnapshot(
                    snapshot,
                    image: sourceImage,
                    cachedInput: inputTexture
                )
                renderContinuation.yield(result)
            } catch {
                print("[ProcessingCoordinator] Pipeline error: \(error)")
            }

            isProcessing.store(false, ordering: .releasing)
        }
    }

    /// Enqueue a snapshot for processing. Non-blocking, always returns immediately.
    func enqueue(_ snapshot: EditSnapshot) {
        editContinuation.yield(snapshot)
    }

    /// Stop the processing loop.
    func stop() {
        editContinuation.finish()
        renderContinuation.finish()
    }

    // MARK: - Pipeline Execution

    /// Execute all active effects on the source image with the given snapshot.
    private func processSnapshot(
        _ snapshot: EditSnapshot,
        image: CIImage,
        cachedInput: MTLTexture?
    ) async throws -> CIImage {
        // Fast path: when the snapshot is fully neutral (e.g. right after
        // loading a photo, before any slider moves) skip texture upload and
        // GPU work entirely. The UI needs the source image to display, so
        // yield it directly without materializing any intermediate texture.
        if !effects.contains(where: { $0.isActive(for: snapshot) }) {
            return image
        }

        // Reuse the pipeline-scoped texture uploaded at `start(with:)` time
        // whenever available. Only re-upload if the cached one is missing
        // (initial upload failed) or stale.
        let inputTexture: MTLTexture
        if let cachedInput {
            inputTexture = cachedInput
        } else {
            inputTexture = try await metal.makeTexture(from: image)
        }
        let width = inputTexture.width
        let height = inputTexture.height

        let commandBuffer = try metal.makeCommandBuffer()

        // Per-process heap pools intermediate temps across the chain.
        // Capacity matches `ImagePipeline.heapCapacity` (worst-case live
        // set across the chain). Allocator falls back to direct
        // `makeTexture` per allocation when the heap is unavailable.
        let heap = metal.makeHeap(width: width, height: height, capacity: 8)
        let allocator = HeapTextureAllocator(
            metal: metal, heap: heap, width: width, height: height
        )

        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: width,
            height: height,
            imageDiagonal: sqrtf(Float(width * width + height * height)),
            allocator: allocator
        )

        var current = inputTexture

        for effect in effects {
            guard effect.isActive(for: snapshot) else { continue }
            current = try effect.apply(input: current, snapshot: snapshot, context: context)
            // Mark consumed intermediates aliasable so the next effect's
            // allocations can reuse their heap slots.
            allocator.releaseAll(except: current)
        }

        try await metal.commitAndWait(commandBuffer)

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }
}
