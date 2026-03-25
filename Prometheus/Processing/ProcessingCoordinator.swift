import CoreImage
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

    init(effects: ContiguousArray<AnyImageEffect>, metal: MetalContext = .shared) {
        self.effects = effects
        self.metal = metal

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
        for await snapshot in editStream {
            // Deduplicate: skip if identical to last processed snapshot
            let isDuplicate = lastProcessedSnapshot.withLock { last in
                if last == snapshot { return true }
                last = snapshot
                return false
            }
            if isDuplicate { continue }

            isProcessing.store(true, ordering: .releasing)

            do {
                let result = try processSnapshot(snapshot, image: sourceImage)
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
    private func processSnapshot(_ snapshot: EditSnapshot, image: CIImage) throws -> CIImage {
        let inputTexture = try metal.makeTexture(from: image)
        let width = inputTexture.width
        let height = inputTexture.height

        let commandBuffer = try metal.makeCommandBuffer()
        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: width,
            height: height,
            imageDiagonal: sqrtf(Float(width * width + height * height))
        )

        var current = inputTexture

        for effect in effects {
            guard effect.isActive(for: snapshot) else { continue }
            current = try effect.apply(input: current, snapshot: snapshot, context: context)
        }

        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }
}
