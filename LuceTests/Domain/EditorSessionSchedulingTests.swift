import AemiConcurrency
import AemiTesting
import CoreImage
import Dependence
import Foundation
import Testing

@testable import Luce

/// Deterministic scheduling tests for `EditorSession`'s injected
/// clock + `TaskProvider` seams.
///
/// The session is constructed headlessly: `@Dependency(\.metalContext)`
/// resolves the live simulator GPU (Metal has no meaningful fake), the
/// `PhotoEditStore` points at a unique temp URL, and no photo library /
/// import machinery is touched. Debounces are driven with
/// `TestClock.advance(by:)` after a `waitForSleepers` rendezvous;
/// spawned work is awaited with `TaskProviderSpy.waitForAllTasks()` —
/// no wall-clock sleeps anywhere.
@Suite("EditorSession Scheduling")
struct EditorSessionSchedulingTests {
    // MARK: - RAW-redecode debounce

    @MainActor
    @Test func rawRedecodeDebounceCoalescesRapidCalls() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let session = makeSession(clock: clock, taskProvider: spy)
        let commits = CountBox()

        // Two rapid schedules: the second cancels the first before its
        // body ever reaches `clock.sleep`, so the cancelled task never
        // registers a sleeper (TestClock checks cancellation up front)
        // and only the surviving decode can fire its commit callback.
        session.scheduleRAWRedecode(draft: false, delayMilliseconds: 100) {
            commits.count += 1
        }
        session.scheduleRAWRedecode(draft: false, delayMilliseconds: 100) {
            commits.count += 1
        }
        #expect(spy.spawnedTaskCount == 2)

        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(100))
        try await spy.waitForAllTasks()

        #expect(commits.count == 1)
        #expect(spy.completedTaskCount == 2)
    }

    @MainActor
    @Test func forcedNativeRAWFailureStopsBeforeCompatibilityFallback() async throws {
        let suiteName = "EditorSessionSchedulingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)
        settings.forceNativeRAWEngine = true

        try await withDependencies {
            $0.appSettings = settings
        } operation: { @MainActor in
            let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
            let session = makeSession(clock: TestClock(), taskProvider: spy)
            let payload = try #require(
                ImageDocument.makeLoadPayload(
                    from: DNGTestFixture.linearRaw(),
                    forceNativeRAWEngine: true
                )
            )
            session.document = ImageDocument(payload: payload)
            // Custom white balance is the one develop control the native engine still can't
            // model in the session's plan(for:) context (supportsNativeWhiteBalance defaults to
            // false); every other control now renders natively, so it's the fallback trigger.
            session.document.rawSettings.temperature = 8000
            session.isProcessing = true
            let failure = StringBox()
            session.onNativeRAWEngineFailure = { failure.value = $0 }

            session.scheduleRAWRedecode(draft: false, delayMilliseconds: 0)
            try await spy.waitForAllTasks()

            #expect(
                failure.value?.contains(
                    RAWNativeUnsupportedFeature.whiteBalance.rawValue
                )
                    == true
            )
            #expect(session.isProcessing == false)
            #expect(session.document.nativePreviewTexture == nil)
            #expect(spy.spawnedTaskCount == 1)
        }
    }

    // MARK: - Baseline native RAW attempt

    /// The from-scratch native engine is now the DEFAULT preview for a
    /// freshly-opened, native-capable RAW: the baseline attempt installs a
    /// native texture with `forceNativeRAWEngine == false` (no override) and
    /// neutral settings — no slider move required.
    @MainActor
    @Test func nativeCapableRAWBaselineAttemptInstallsNativeTexture() async throws {
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let session = makeSession(clock: TestClock(), taskProvider: spy)
        let payload = try #require(
            ImageDocument.makeLoadPayload(
                from: DNGTestFixture.linearRaw(),
                forceNativeRAWEngine: true
            )
        )
        session.document = ImageDocument(payload: payload)

        session.scheduleBaselineNativeRAWAttempt()
        #expect(spy.spawnedTaskCount == 1)

        // Awaits the attempt (`.work`) plus the baseline render it spawns on
        // success; the three pipeline observation loops are excluded from
        // `waitForAllTasks` by their `.observation` role.
        try await spy.waitForAllTasks()

        #expect(session.document.nativePreviewTexture != nil)

        // Teardown: stop the pipeline the attempt started and cancel the
        // observation loops so they don't outlive the test.
        session.stopProcessingPipeline()
        spy.cancelObservations()
        spy.cancelPendingWork()
    }

    /// A proprietary RAW edit the native engine does not model must fall
    /// back to the compatibility decoder gracefully when
    /// `forceNativeRAWEngine == false`: no native texture, no thrown error,
    /// and the on-screen thumbnail / CIRAWFilter render is left untouched.
    @MainActor
    @Test func proprietaryEditBaselineAttemptFallsBackGracefully() async throws {
        let spy = TaskProviderSpy(defaultTimeout: .seconds(30))
        let session = makeSession(clock: TestClock(), taskProvider: spy)
        let payload = try #require(
            ImageDocument.makeLoadPayload(
                from: DNGTestFixture.linearRaw(),
                forceNativeRAWEngine: true
            )
        )
        session.document = ImageDocument(payload: payload)
        // Custom white balance keeps `canRenderNatively == false` (the session's plan(for:)
        // context defaults supportsNativeWhiteBalance to false); every other develop control
        // now renders natively after the NR/moiré work.
        session.document.rawSettings.temperature = 8000
        let failure = StringBox()
        session.onNativeRAWEngineFailure = { failure.value = $0 }

        session.scheduleBaselineNativeRAWAttempt()
        #expect(spy.spawnedTaskCount == 1)

        // The graceful path does no pipeline restart and no baseline render,
        // so only the attempt task exists — it settles into a no-op.
        try await spy.waitForAllTasks()

        #expect(session.document.nativePreviewTexture == nil)
        #expect(failure.value == nil)
    }

    /// A non-RAW document (no `nativeRAWSource`, `hasRAWData == false`) must
    /// not even spawn the attempt task — standard/HEIC/JPEG opens are
    /// unaffected by the new baseline routing.
    @MainActor
    @Test func nonRAWBaselineAttemptNoOps() async throws {
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let session = makeSession(clock: TestClock(), taskProvider: spy)
        session.document = ImageDocument(payload: Self.makePayload())

        session.scheduleBaselineNativeRAWAttempt()

        #expect(spy.spawnedTaskCount == 0)
        #expect(session.document.nativePreviewTexture == nil)
    }

    // MARK: - Persistence debounce

    @MainActor
    @Test func persistenceDebounceCoalescesToLatestEdit() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let store = PhotoEditStore(url: Self.temporaryStoreURL())
        let session = makeSession(store: store, clock: clock, taskProvider: spy)

        // Each schedule freezes `document.photoEdit` at call time. The
        // second call cancels the first task before it sleeps, so only
        // the latest edit may reach the store.
        session.document.parameters.exposure = 0.5
        session.schedulePersistence()
        session.document.parameters.exposure = 1.5
        session.schedulePersistence()
        #expect(spy.spawnedTaskCount == 2)

        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(300))
        try await spy.waitForAllTasks()

        let saved = await store.edit(for: session.document.asset.persistentID)
        #expect(saved?.snapshot.exposure == 1.5)
        #expect(spy.completedTaskCount == 2)
    }

    // MARK: - Spawn roles / teardown

    @MainActor
    @Test func processingLoopsRegisterAsObservations() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let session = makeSession(clock: clock, taskProvider: spy)
        #expect(spy.observationCount == 0)

        session.document = ImageDocument(payload: Self.makePayload())
        session.startProcessingPipeline()

        // Processing loop (detached), render-stream loop, and
        // conversion-stream loop are flow-lifetime observers: they only
        // end when their stream finishes or they are cancelled, so the
        // spy must register them for cancel-only teardown — never for
        // completion-waiting.
        #expect(spy.observationCount == 3)

        // Teardown: stop the pipeline and cancel the stream loops so
        // they don't outlive the test.
        session.stopProcessingPipeline()
        spy.cancelObservations()
        spy.cancelPendingWork()
    }

    @MainActor
    @Test func baselineRenderRunsAsAwaitableWorkTask() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(90))
        let session = makeSession(clock: clock, taskProvider: spy)
        session.document = ImageDocument(payload: Self.makePayload())

        session.scheduleBaselineRender()
        #expect(spy.spawnedTaskCount == 1)

        // The wrapper is a `.work` task, so its real completion —
        // including the inner raw `Task.detached` render it awaits —
        // is observable without polling.
        try await spy.waitForAllTasks()

        #expect(session.baselineProcessedImage != nil)
        #expect(spy.completedTaskCount == 1)
    }

    // MARK: - Helpers

    @MainActor
    private func makeSession(
        store: PhotoEditStore? = nil,
        clock: TestClock,
        taskProvider: TaskProviderSpy
    ) -> EditorSession {
        EditorSession(
            photoEditStore: store ?? PhotoEditStore(url: Self.temporaryStoreURL()),
            clock: clock,
            taskProvider: taskProvider
        )
    }

    private static func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "EditorSessionSchedulingTests-\(UUID().uuidString)",
                isDirectory: true
            )
            .appendingPathComponent("PhotoEdits.json")
    }

    /// Minimal 4×4 solid-gray payload — mirrors the fixture used by
    /// `EditorPresenterBaselineTests`. No RAW data, no asset bytes, so
    /// neither the depth loader nor the RAW decoder is exercised.
    private static func makePayload() -> ImageDocument.LoadPayload {
        let ci = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))

        return ImageDocument.LoadPayload(
            originalImage: ci,
            previewImage: ci,
            isProRAW: false,
            metadata: ImageMetadata(),
            pixelWidth: 4,
            pixelHeight: 4,
            colorSpace: nil,
            sourceProperties: nil,
            sourceMetadata: nil,
            rawData: nil,
            persistentID: "test:scheduling",
            assetData: nil,
            supportsLensCorrection: false,
            supportsMoireReduction: false,
            supportsRawContrast: false,
            supportsHighlightRecovery: false,
            rawNeutralTemperature: nil,
            rawNeutralTint: nil
        )
    }
}

// MARK: - Test doubles

/// Reference wrapper for `@MainActor` callback observation — mirrors
/// the `CountBox` pattern in `UndoControllerTests`.
@MainActor
private final class CountBox {
    var count: Int = 0
}

@MainActor
private final class StringBox {
    var value: String?
}
