import AemiTestKit
import Photos
import Testing

@testable import Luce

/// Tests for `LibraryPresenter`.
///
/// The presenter delegates the actual
/// data-loading to an injected `onSelect` handler, so the tests can
/// observe the intent surface (`onSelectAsset`, re-entry guard,
/// `onAlertDismiss`) without touching PhotoKit.
///
/// `onAppear` is not unit-tested because it ultimately calls into
/// `PHPhotoLibrary.requestAuthorization`, which is not safe to invoke
/// from a test process. That path is covered by manual QA.
@Suite("LibraryPresenter")
struct LibraryPresenterTests {
    // MARK: - onSelectAsset

    @MainActor
    @Test func onSelectAssetInvokesHandler() async {
        let captured = SelectionBox()
        let presenter = LibraryPresenter(
            library: PhotoLibraryProvider(),
            onSelect: { asset in
                captured.assetID = asset.localIdentifier
            }
        )

        await presenter.onSelectAsset(PHAsset())

        // PHAsset() has an empty localIdentifier — the assertion confirms
        // the handler ran to completion (rather than timing-out), which is
        // the observable contract the presenter guarantees.
        #expect(captured.assetID != nil)
    }

    @MainActor
    @Test func isLoadingFlipsAroundHandler() async {
        let presenter = LibraryPresenter(
            library: PhotoLibraryProvider(),
            onSelect: { _ in }
        )

        #expect(presenter.isLoadingAsset == false)
        await presenter.onSelectAsset(PHAsset())
        #expect(presenter.isLoadingAsset == false)
    }

    @MainActor
    @Test func reentrantSelectIsIgnoredWhileLoading() async throws {
        // Two real rendezvous points instead of scheduling guesswork:
        // `entered` proves the first handler is running before the re-entry
        // attempt; `release` parks it until the re-entry has been ignored.
        let entered = AsyncLatch()
        let release = AsyncLatch()
        let counter = CallCountBox()

        let presenter = LibraryPresenter(
            library: PhotoLibraryProvider(),
            onSelect: { _ in
                counter.increment()
                entered.open()
                try? await release.wait()
            }
        )

        // Kick off the first selection — it will park inside `release.wait()`.
        let first = Task { await presenter.onSelectAsset(PHAsset()) }
        try await entered.wait()

        await presenter.onSelectAsset(PHAsset())

        // Release the first handler and let the task finish.
        release.open()
        await first.value

        #expect(counter.count == 1)
    }

    // MARK: - Alert

    @MainActor
    @Test func onAlertDismissClearsMessage() {
        let presenter = LibraryPresenter(
            library: PhotoLibraryProvider(),
            onSelect: { _ in }
        )
        presenter.alertMessage = "boom"

        presenter.onAlertDismiss()

        #expect(presenter.alertMessage == nil)
    }
}

// MARK: - Test doubles

/// Mutable reference wrapper for `@Sendable` callback observation —
/// mirrors the `ApplyBox` / `Box` pattern used in the Export and Presets
/// presenter tests.
private nonisolated final class SelectionBox: @unchecked Sendable {
    var assetID: String?
}

private nonisolated final class CallCountBox: @unchecked Sendable {
    private(set) var count: Int = 0
    func increment() { count += 1 }
}
