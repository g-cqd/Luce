import AemiRuntime
import AemiTestKit
import Foundation
import Testing
import simd

@testable import Luce

/// Headless tests for `FocusPullCoordinator`'s scheduling seams.
///
/// The coordinator is constructible without fixtures (live simulator
/// Metal + the shared `DepthSource` dependency), but the happy tap
/// path only reaches the write + reticle once real disparity resolves —
/// which needs an asset carrying a captured depth plane. These tests
/// therefore cover:
///  - the resolve-task lifecycle on the documented "no depth" silent
///    no-op path (the ~95 % case), and
///  - the clock-driven reticle dismissal via the DEBUG-only
///    `showReticleForTesting` hook.
/// The resolver math itself is covered by `FocusPullResolverTests`.
@Suite("FocusPullCoordinator")
struct FocusPullCoordinatorTests {
    // MARK: - No-depth tap path

    @MainActor
    @Test func tapWithoutDepthResolvesToSilentNoOp() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let harness = Harness(clock: clock, taskProvider: spy)

        let disparityBefore = harness.session.document.parameters.apertureFocusDisparity
        let focusPointBefore = harness.session.document.parameters.quickBokehFocusPoint

        harness.coordinator.handleTap(uv: SIMD2<Float>(0.25, 0.25))
        #expect(spy.spawnedCount == 1)

        try await spy.waitForAllTasks()

        // No depth resolved → no parameter writes, no reticle.
        #expect(harness.coordinator.reticle == nil)
        #expect(
            harness.session.document.parameters.apertureFocusDisparity == disparityBefore
        )
        #expect(
            harness.session.document.parameters.quickBokehFocusPoint == focusPointBefore
        )
    }

    @MainActor
    @Test func rapidTapsCancelTheInFlightResolve() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let harness = Harness(clock: clock, taskProvider: spy)

        // Cancel-before-launch: the second tap supersedes the first
        // resolve task before it can write anything.
        harness.coordinator.handleTap(uv: SIMD2<Float>(0.2, 0.2))
        harness.coordinator.handleTap(uv: SIMD2<Float>(0.8, 0.8))
        #expect(spy.spawnedCount == 2)

        try await spy.waitForAllTasks()

        #expect(harness.coordinator.reticle == nil)
    }

    // MARK: - Reticle lifecycle

    @MainActor
    @Test func reticleDismissesWhenClockPassesDuration() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let harness = Harness(clock: clock, taskProvider: spy)

        harness.coordinator.showReticleForTesting(at: SIMD2<Float>(0.5, 0.5))
        #expect(harness.coordinator.reticle != nil)
        #expect(spy.spawnedCount == 1)

        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(500))
        try await spy.waitForAllTasks()

        #expect(harness.coordinator.reticle == nil)
    }

    @MainActor
    @Test func newReticleSupersedesPendingDismiss() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let harness = Harness(clock: clock, taskProvider: spy)

        harness.coordinator.showReticleForTesting(at: SIMD2<Float>(0.3, 0.3))
        let firstID = harness.coordinator.reticle?.id
        try await clock.waitForSleepers(atLeast: 1)

        // A fresh reticle cancels the pending dismiss and re-arms it.
        harness.coordinator.showReticleForTesting(at: SIMD2<Float>(0.7, 0.7))
        #expect(harness.coordinator.reticle != nil)
        #expect(harness.coordinator.reticle?.id != firstID)
        #expect(spy.spawnedCount == 2)

        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(500))
        try await spy.waitForAllTasks()

        #expect(harness.coordinator.reticle == nil)
    }
}

// MARK: - Harness

/// Retains the full object graph — the coordinator holds `session` and
/// `adjustments` weakly, so the harness must keep them alive for the
/// duration of a test.
@MainActor
private struct Harness {
    let session: EditorSession
    let undoController: UndoController
    let adjustments: AdjustmentPresenter
    let coordinator: FocusPullCoordinator

    init(clock: TestClock, taskProvider: TaskProviderSpy) {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "FocusPullCoordinatorTests-\(UUID().uuidString)",
                isDirectory: true
            )
            .appendingPathComponent("PhotoEdits.json")
        // The session keeps its default clock/provider: none of these
        // paths spawn session-side work, and a dedicated spy for the
        // coordinator keeps the task accounting unambiguous.
        let session = EditorSession(photoEditStore: PhotoEditStore(url: storeURL))
        let undoController = UndoController()
        let adjustments = AdjustmentPresenter(
            session: session,
            undoController: undoController
        )
        self.session = session
        self.undoController = undoController
        self.adjustments = adjustments
        self.coordinator = FocusPullCoordinator(
            session: session,
            adjustments: adjustments,
            metal: session.metal,
            depthSource: session.depthSource,
            clock: clock,
            taskProvider: taskProvider
        )
    }
}
