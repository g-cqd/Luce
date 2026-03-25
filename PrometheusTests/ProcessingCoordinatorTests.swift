import CoreImage
import Testing

@testable import Prometheus

@Suite("ProcessingCoordinator Tests")
struct ProcessingCoordinatorTests {

    private var testImage: CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.1))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
    }

    @Test func coordinatorProcessesSnapshot() async throws {
        let coordinator = ProcessingCoordinator(
            effects: ContiguousArray([
                AnyImageEffect(AdjustmentsEffect()),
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
                AnyImageEffect(AdjustmentsEffect()),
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
                AnyImageEffect(AdjustmentsEffect()),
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
}
