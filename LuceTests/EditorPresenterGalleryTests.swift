import AemiConcurrency
import AemiTesting
import CoreImage
import Dependence
import Testing

@testable import Luce

/// End-to-end photo-switch tests for `EditorPresenter` against the live
/// `PhotoImportClient` decode path.
///
/// Two determinism seams:
/// - `withHostDependencies` (app-image binder) instead of
///   `withDependencies`: the test bundle embeds its own static copy of
///   `Dependence`, so binding the override on the test image leaves the
///   presenter — which resolves through the app image's task-local —
///   reading the `.unimplemented` default. See `DependencyTestSupport`.
/// - `TestClock` + `TaskProviderSpy`: the 100 ms history-commit and
///   300 ms persistence debounces are released with `advance(by:)`
///   after `waitForSleepers` rendezvous — no wall-clock waits.
@Suite("EditorPresenter Gallery Tests")
struct EditorPresenterGalleryTests {
    @MainActor
    @Test func loadImageSetsActivePhotoAndRestoresPersistedEdits() async throws {
        try await withHostDependencies {
            $0.photoImport = .live
        } operation: { @MainActor in
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let clock = TestClock()
            let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
            let viewModel = EditorPresenter(
                photoEditStore: PhotoEditStore(url: storeURL),
                clock: clock,
                taskProvider: spy
            )
            defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

            let firstID = "file:/tmp/\(UUID().uuidString)-1.png"
            let secondID = "file:/tmp/\(UUID().uuidString)-2.png"

            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: firstID)
            #expect(viewModel.activePhotoID == firstID)

            // Drive the commit debounce (100 ms), then the persistence
            // debounce (300 ms), each behind its own sleeper rendezvous.
            let commit = TaskGate()
            viewModel.undoController.onDidCommit = { _ in commit.open() }
            viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.2)
            try await clock.waitForSleepers()
            clock.advance(by: .milliseconds(100))
            // Suspending here lets the released commit run: it opens the
            // gate (a latch — safe to await afterwards) and spawns the
            // persistence task, whose `clock.sleep` registration is the
            // one additional sleeper this rendezvous waits for.
            try await clock.waitForSleepers()
            try await commit.wait()
            clock.advance(by: .milliseconds(300))
            await viewModel.session.awaitPendingPersistence()

            await viewModel.loadImage(
                data: makePNGData(red: 0, green: 1, blue: 0), sourceIdentifier: secondID)

            #expect(viewModel.activePhotoID == secondID)

            // Reload the first image — edits should be restored from
            // persistence. `loadImage(...)` is async and awaits the full
            // `install(payload:)` flow including persisted-edit restore,
            // so no further wait is needed.
            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: firstID)

            #expect(viewModel.activePhotoID == firstID)
            #expect(viewModel.document.parameters.exposure == 1.2)
        }
    }

    @MainActor
    @Test func clearActivePhotoResetsEditor() async throws {
        await withHostDependencies {
            $0.photoImport = .live
        } operation: { @MainActor in
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let clock = TestClock()
            let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
            let viewModel = EditorPresenter(
                photoEditStore: PhotoEditStore(url: storeURL),
                clock: clock,
                taskProvider: spy
            )
            defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

            let onlyID = "file:/tmp/\(UUID().uuidString).png"
            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: onlyID)

            #expect(viewModel.activePhotoID == onlyID)

            viewModel.clearActivePhoto()

            #expect(viewModel.activePhotoID == nil)
            #expect(viewModel.document.originalImage == nil)
        }
    }

    @MainActor
    @Test func editedPhotoIDsTracksModifiedPhotos() async throws {
        try await withHostDependencies {
            $0.photoImport = .live
        } operation: { @MainActor in
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let store = PhotoEditStore(url: storeURL)
            let clock = TestClock()
            let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
            let viewModel = EditorPresenter(
                photoEditStore: store,
                clock: clock,
                taskProvider: spy
            )
            defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

            let photoID = "file:/tmp/\(UUID().uuidString).png"

            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: photoID)

            let commit = TaskGate()
            viewModel.undoController.onDidCommit = { _ in commit.open() }
            viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.5)
            // Commit debounce → sleeper → release; then persistence
            // debounce → sleeper → release. Same two-phase rendezvous as
            // above — virtual time instead of an 800 ms wall-clock sleep.
            try await clock.waitForSleepers()
            clock.advance(by: .milliseconds(100))
            try await clock.waitForSleepers()
            try await commit.wait()
            clock.advance(by: .milliseconds(300))
            await viewModel.session.awaitPendingPersistence()

            #expect(viewModel.editedPhotoIDs.contains(photoID))
            let savedEdit = await store.edit(for: photoID)
            #expect(savedEdit != nil)
        }
    }

    private func makePNGData(red: CGFloat, green: CGFloat, blue: CGFloat) -> Data {
        let ciImage = CIImage(color: CIColor(red: red, green: green, blue: blue))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard
            let data = context.pngRepresentation(
                of: ciImage,
                format: .RGBA8,
                colorSpace: space
            )
        else {
            preconditionFailure("CIContext.pngRepresentation must succeed for solid-color test fixtures")
        }
        return data
    }
}
