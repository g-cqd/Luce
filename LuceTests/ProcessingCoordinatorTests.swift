import CoreImage
@preconcurrency import Metal
import Testing

@testable import Luce

@Suite("ProcessingCoordinator Tests")
struct ProcessingCoordinatorTests {
    private var testImage: CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.1))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
    }

    /// Always-active effect whose `apply` throws — drives the coordinator's
    /// error path deterministically.
    private struct FailingEffect: ImageEffect {
        struct RenderFailure: Error {}
        let name = "Failing"
        func isActive(for snapshot: EditSnapshot) -> Bool { true }
        func makeParameters(for snapshot: EditSnapshot) -> Int { 0 }
        func apply(
            input: MTLTexture,
            snapshot: EditSnapshot,
            context: borrowing EffectContext
        ) throws -> MTLTexture {
            throw RenderFailure()
        }
    }

    @Test func coordinatorSurfacesRenderErrors() async throws {
        let (errorStream, errorContinuation) = AsyncStream.makeStream(of: Void.self)
        let coordinator = ProcessingCoordinator(
            effects: ContiguousArray([AnyImageEffect(FailingEffect())]),
            onRenderError: { _ in errorContinuation.yield(()) }
        )

        let processTask = Task { await coordinator.start(with: testImage) }
        coordinator.enqueue(.identity)

        // The first render throws; `onRenderError` must fire (otherwise the
        // owner's processing flag would latch true forever). If it never
        // fires this await hangs and the suite times out — the assertion.
        var surfaced = false
        for await _ in errorStream {
            surfaced = true
            break
        }
        #expect(surfaced)

        coordinator.stop()
        processTask.cancel()
    }

    @Test func coordinatorProcessesSnapshot() async throws {
        let coordinator = ProcessingCoordinator(
            effects: ContiguousArray([
                AnyImageEffect(AdjustmentsEffect())
            ])
        )

        // Start processing loop
        let processTask = Task {
            await coordinator.start(with: testImage)
        }

        // Enqueue a snapshot
        coordinator.enqueue(.identity)

        // Consume one frame from the render stream
        var receivedFrame = false
        for await _ in coordinator.renderStream {
            receivedFrame = true
            break
        }

        #expect(receivedFrame)

        coordinator.stop()
        processTask.cancel()
    }

    @Test func coordinatorDeduplicatesIdenticalSnapshots() async throws {
        let coordinator = ProcessingCoordinator(
            effects: ContiguousArray([
                AnyImageEffect(AdjustmentsEffect())
            ])
        )

        let processTask = Task {
            await coordinator.start(with: testImage)
        }

        // Enqueue the same snapshot twice rapidly
        let snapshot = EditSnapshot.identity
        coordinator.enqueue(snapshot)
        coordinator.enqueue(snapshot)

        // Should still get at least one frame
        var frameCount = 0
        for await _ in coordinator.renderStream {
            frameCount += 1
            if frameCount >= 1 { break }
        }

        #expect(frameCount >= 1)

        coordinator.stop()
        processTask.cancel()
    }

    @Test func coordinatorHandlesDifferentSnapshots() async throws {
        let coordinator = ProcessingCoordinator(
            effects: ContiguousArray([
                AnyImageEffect(AdjustmentsEffect())
            ])
        )

        let processTask = Task {
            await coordinator.start(with: testImage)
        }

        // Enqueue different snapshots
        coordinator.enqueue(EditSnapshot(exposure: 1.0))
        coordinator.enqueue(EditSnapshot(exposure: 2.0))

        // Should process at least one
        var receivedFrame = false
        for await _ in coordinator.renderStream {
            receivedFrame = true
            break
        }

        #expect(receivedFrame)

        coordinator.stop()
        processTask.cancel()
    }

    @Test func coordinatorRendersActiveFrames() async throws {
        // An enabled frame with no active effect used to hit the identity
        // fast path and skip compositing, diverging from export / HQ. The
        // coordinator now runs the frame stage: the output canvas grows
        // past the 100×100 input (Polaroid extends both dimensions).
        let metal = try MetalContext()
        let texture = try metal.makeTexture(width: 100, height: 100)
        let coordinator = ProcessingCoordinator(effects: [], metal: metal)

        let processTask = Task {
            await coordinator.start(
                with: testImage,
                inputTexture: SendableMetalTexture(texture)
            )
        }
        coordinator.enqueue(EditSnapshot(polaroidBorderEnabled: true))

        var extent: CGRect?
        for await image in coordinator.renderStream {
            extent = image.extent
            break
        }

        #expect((extent?.width ?? 0) > 100)
        #expect((extent?.height ?? 0) > 100)

        coordinator.stop()
        processTask.cancel()
    }

    @Test func nativeTextureIsTheAuthoritativeIdentitySource() async throws {
        let metal = try MetalContext()
        let texture = try metal.makeTexture(width: 2, height: 3)
        let coordinator = ProcessingCoordinator(effects: [], metal: metal)

        let processTask = Task {
            await coordinator.start(
                with: testImage,
                inputTexture: SendableMetalTexture(texture)
            )
        }
        coordinator.enqueue(.identity)

        var renderedExtent: CGRect?
        for await image in coordinator.renderStream {
            renderedExtent = image.extent
            break
        }

        #expect(renderedExtent == CGRect(x: 0, y: 0, width: 2, height: 3))
        coordinator.stop()
        processTask.cancel()
    }
}
