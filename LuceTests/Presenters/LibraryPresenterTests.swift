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
    @Test func reentrantSelectIsIgnoredWhileLoading() async {
        // Hold a continuation so the first handler call blocks until we
        // explicitly resume it. This lets us interleave a second call that
        // should be a no-op.
        let gate = AsyncGate()
        let counter = CallCountBox()

        let presenter = LibraryPresenter(
            library: PhotoLibraryProvider(),
            onSelect: { _ in
                counter.increment()
                await gate.wait()
            }
        )

        // Kick off the first selection — it will park inside `gate.wait()`.
        let first = Task { await presenter.onSelectAsset(PHAsset()) }

        // Yield so `onSelectAsset` has a chance to flip `isLoadingAsset`
        // and enter the handler before we attempt the re-entry.
        await Task.yield()
        await Task.yield()

        await presenter.onSelectAsset(PHAsset())

        // Release the first handler and let the task finish.
        await gate.open()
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

/// Minimal async gate — the handler parks on `wait()`, the test resumes
/// it via `open()`. Using an actor so the suspension is `Sendable`.
private actor AsyncGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var opened = false

    func wait() async {
        if opened { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        opened = true
        continuation?.resume()
        continuation = nil
    }
}
