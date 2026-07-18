import AemiConcurrency
import AemiTesting
import CoreImage
import Dependence
import Testing

@testable import Luce

/// Tests for `HQViewportController` — the focused controller that owns
/// the HQ overlay surface extracted from `EditorPresenter`.
///
/// The short-circuit tests exercise the paths that bail before the
/// `HQPreviewRenderer` actor is awoken: fit-view, degenerate pixel
/// sizes, nil source, and explicit invalidation. The render-path tests
/// use the `init(renderer:taskProvider:)` hook with a `TaskProviderSpy`
/// so the latest-wins / stale-drop guarantees are asserted against
/// real render completion (live simulator Metal) instead of polling.
@Suite("HQViewportController")
struct HQViewportControllerTests {
    // MARK: - Fit view

    @MainActor
    @Test func fitViewClearsOverlay() {
        let controller = HQViewportController(pipeline: ImagePipeline())
        // Seed a bogus overlay so we can assert it gets cleared rather
        // than simply remaining nil.
        controller.setOverlayForTesting(Self.makeSentinelOverlay())

        controller.updateViewport(
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            pixelSize: CGSize(width: 512, height: 512),
            source: makeTestSource(),
            snapshot: .identity
        )

        #expect(controller.overlay == nil)
    }

    // MARK: - Nil source

    @MainActor
    @Test func nilSourceClearsOverlay() {
        let controller = HQViewportController(pipeline: ImagePipeline())
        controller.setOverlayForTesting(Self.makeSentinelOverlay())

        controller.updateViewport(
            normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5),
            pixelSize: CGSize(width: 512, height: 512),
            source: nil,
            snapshot: .identity
        )

        #expect(controller.overlay == nil)
    }

    // MARK: - Degenerate pixel size

    @MainActor
    @Test func degeneratePixelSizeClearsOverlay() {
        let controller = HQViewportController(pipeline: ImagePipeline())
        controller.setOverlayForTesting(Self.makeSentinelOverlay())

        controller.updateViewport(
            normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5),
            pixelSize: CGSize(width: 2, height: 2),
            source: makeTestSource(),
            snapshot: .identity
        )

        #expect(controller.overlay == nil)
    }

    // MARK: - Invalidate

    @MainActor
    @Test func invalidateClearsOverlay() {
        let controller = HQViewportController(pipeline: ImagePipeline())
        controller.setOverlayForTesting(Self.makeSentinelOverlay())
        #expect(controller.overlay != nil)

        controller.invalidate()

        #expect(controller.overlay == nil)
    }

    // MARK: - Snapshot provider

    @MainActor
    @Test func setCurrentSnapshotProviderReplacesOracle() {
        let controller = HQViewportController(pipeline: ImagePipeline())
        // Verifies the setter accepts replacement; call-site behavior is
        // exercised in integration. A provider that throws would have
        // crashed a render callback — this test guards the setter's
        // re-entrant contract.
        controller.setCurrentSnapshotProvider { .identity }
        controller.setCurrentSnapshotProvider { EditSnapshot(exposure: 0.5) }
        // No crash, no state change; overlay remains nil.
        #expect(controller.overlay == nil)
    }

    // MARK: - Latest-wins render determinism

    @MainActor
    @Test func rapidViewportUpdatesPublishOnlyTheLatestOverlay() async throws {
        @Dependency(\.metalContext) var metal
        let renderer = HQPreviewRenderer(pipeline: ImagePipeline(), metal: metal)
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let controller = HQViewportController(renderer: renderer, taskProvider: spy)
        let source = makeRenderableSource()

        let firstRect = CGRect(x: 0.1, y: 0.1, width: 0.25, height: 0.25)
        let latestRect = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

        // The second update cancels the first render task before its
        // result can surface — only the latest overlay may publish.
        controller.updateViewport(
            normalizedRect: firstRect,
            pixelSize: CGSize(width: 32, height: 32),
            source: source,
            snapshot: .identity
        )
        controller.updateViewport(
            normalizedRect: latestRect,
            pixelSize: CGSize(width: 32, height: 32),
            source: source,
            snapshot: .identity
        )
        #expect(spy.spawnedTaskCount == 2)

        try await spy.waitForAllTasks()

        #expect(controller.overlay?.normalizedRect == latestRect)
    }

    @MainActor
    @Test func invalidateDropsInFlightRenderResult() async throws {
        @Dependency(\.metalContext) var metal
        let renderer = HQPreviewRenderer(pipeline: ImagePipeline(), metal: metal)
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let controller = HQViewportController(renderer: renderer, taskProvider: spy)

        controller.updateViewport(
            normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5),
            pixelSize: CGSize(width: 32, height: 32),
            source: makeRenderableSource(),
            snapshot: .identity
        )
        // Cancels the in-flight render and spawns the fire-and-forget
        // renderer invalidation — both tracked as work by the spy.
        controller.invalidate()
        #expect(controller.overlay == nil)
        #expect(spy.spawnedTaskCount == 2)

        try await spy.waitForAllTasks()

        // The cancelled render's late result must not resurface.
        #expect(controller.overlay == nil)
    }

    // MARK: - Helpers

    /// 64×64 solid-color source for the real-render tests — matches the
    /// fixture size `HQPreviewRendererCacheTests` uses against Metal.
    private func makeRenderableSource() -> CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.7))
            .cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
    }

    private func makeTestSource() -> CIImage {
        // Tiny 16x16 solid-color CIImage — enough to have a non-empty
        // extent so the viewport math doesn't short-circuit on source
        // size, but never actually rendered in these tests because
        // every scenario here short-circuits before the render task.
        CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
    }

    private static func makeSentinelOverlay() -> ImageCanvas.HQOverlay {
        // A 4×4 sentinel CGImage is enough for Equatable; the tests never
        // inspect the pixels, only that `overlay` becomes non-nil after
        // seeding and nil after the controller clears it.
        let ctx = CIContext()
        let seed = CIImage(color: .red).cropped(
            to: CGRect(x: 0, y: 0, width: 4, height: 4)
        )
        guard let cg = ctx.createCGImage(seed, from: seed.extent) else {
            preconditionFailure("CIContext.createCGImage must succeed for a 4x4 solid-color seed")
        }
        return ImageCanvas.HQOverlay(
            image: cg,
            normalizedRect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        )
    }
}
