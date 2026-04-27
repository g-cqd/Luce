import ConcurrencyExtras
import Dependencies
import Foundation
import Testing

@testable import Luce

/// Pilot test for the `swift-dependencies` adoption.
///
/// Demonstrates that:
///   1. `EditorPresenter` reads `\.photoImport` from the ambient
///      `withDependencies` scope — no init-parameter plumbing required.
///   2. The other three closures default to `.unimplemented` via
///      `testValue`, so an accidental dependency reach in production code
///      surfaces immediately as a test failure rather than silently using
///      the live implementation.
///   3. `LockIsolated` (from `swift-concurrency-extras`, re-exported by
///      `Dependencies`) gives deterministic capture under Swift 6 strict
///      concurrency without the test having to reach for a custom actor.
@Suite("EditorPresenter — PhotoImport DI")
struct EditorPresenterPhotoImportTests {

    @MainActor
    @Test func loadImageFromDataUsesInjectedPhotoImportClient() async {
        let received = LockIsolated<Data?>(nil)
        let stubPayload = PreviewPayload.sample
        let stub = PhotoImportClient(
            loadPayloadFromPicker: unimplemented(
                "loadPayloadFromPicker should not be called", placeholder: nil
            ),
            loadPayloadFromFileURL: unimplemented(
                "loadPayloadFromFileURL should not be called", placeholder: nil
            ),
            loadPayloadFromAsset: unimplemented(
                "loadPayloadFromAsset should not be called", placeholder: nil
            ),
            loadPayloadFromData: { data, _ in
                received.setValue(data)
                return stubPayload
            }
        )

        await withDependencies {
            $0.photoImport = stub
        } operation: { @MainActor in
            let presenter = EditorPresenter()
            let bytes = Data([0xDE, 0xAD, 0xBE, 0xEF])
            await presenter.loadImage(data: bytes)

            #expect(received.value == bytes)
            #expect(presenter.errorMessage == nil)
        }
    }
}
