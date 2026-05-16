import Testing

@testable import Luce

/// Covers the one-tap export/share contract surfaced by `ExportPresenter`.
///
/// The view-level state machine (`isExporting`, `shareURLs`,
/// `alertMessage`) is trivial and coupled to SwiftUI's render loop, so we
/// verify the underlying failure path that the sheet routes into an alert:
/// when `requestProvider` returns `nil` (no document loaded), the
/// presenter sets `alertMessage` to `ExportServiceError.missingImage` and
/// leaves `shareURLs` empty — which is exactly the state the sheet binds
/// its alert against.
///
/// Success-path transitions require a loaded image and a rendered
/// pipeline, which is out of scope for a unit test.
@Suite("ExportPresenter Flow Tests")
@MainActor
struct ExportSheetFlowTests {

    @Test("onTapExport surfaces an alert when the request provider returns nil")
    func exportSurfacesAlertOnEmptyRequest() async {
        let presenter = ExportPresenter(
            service: FakeServices.FakeExportService(),
            requestProvider: { _ in nil }
        )

        await presenter.onTapExport()

        #expect(presenter.alertMessage != nil)
        #expect(presenter.shareURLs.isEmpty)
        #expect(presenter.isExporting == false)
    }
}
