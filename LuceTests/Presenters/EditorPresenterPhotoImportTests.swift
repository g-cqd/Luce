import AemiRuntime
import AemiTestKit
import Dependence
import DependenceTesting
import Foundation
import Synchronization
import Testing

@testable import Luce

/// Verifies that `EditorPresenter` reads `\.photoImport` from the ambient
/// `g-cqd/Dependence` scope while unexercised closures fail loudly via `reportIssue`.
@Suite("EditorPresenter — PhotoImport DI")
struct EditorPresenterPhotoImportTests {
    @MainActor
    @Test func loadImageFromDataUsesInjectedPhotoImportClient() async {
        let received = Mutex<Data?>(nil)
        let stubPayload = PreviewPayload.sample
        let stub = PhotoImportClient(
            loadPayloadFromPicker: { _ in
                reportIssue("loadPayloadFromPicker should not be called")
                throw DependencyError.unimplemented("loadPayloadFromPicker")
            },
            loadPayloadFromFileURL: { _ in
                reportIssue("loadPayloadFromFileURL should not be called")
                throw DependencyError.unimplemented("loadPayloadFromFileURL")
            },
            loadPayloadFromAsset: { _, _ in
                reportIssue("loadPayloadFromAsset should not be called")
                throw DependencyError.unimplemented("loadPayloadFromAsset")
            },
            loadPayloadFromData: { data, _ in
                received.withLock { $0 = data }
                return stubPayload
            }
        )

        await withDependencies {
            $0.photoImport = stub
        } operation: { @MainActor in
            let presenter = EditorPresenter(
                clock: TestClock(),
                taskProvider: TaskProviderSpy(defaultTimeout: .seconds(5))
            )
            let bytes = Data([0xDE, 0xAD, 0xBE, 0xEF])
            await presenter.loadImage(data: bytes)

            #expect(received.withLock { $0 } == bytes)
            #expect(presenter.errorMessage == nil)
        }
    }
}
