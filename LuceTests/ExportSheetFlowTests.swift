import Testing

@testable import Prometheus

/// Covers the one-tap export/share contract in `ExportSheet`.
///
/// The view-level state machine (`isExporting`, `showingSystemShare`) is
/// trivial and coupled to SwiftUI's render loop, so rather than mock the
/// view we verify the underlying failure path that the sheet routes into
/// an alert: `viewModel.shareImage()` on an empty view model throws,
/// which drives `performExportAndShare()` into its `catch` branch and
/// keeps `showingSystemShare` false.
///
/// Success-path transitions are manually verified — they require a loaded
/// image and a rendered pipeline, which is out of scope for a unit test.
@Suite("ExportSheet Flow Tests")
@MainActor
struct ExportSheetFlowTests {

    @Test("shareImage throws when there is no loaded image")
    func shareImageThrowsOnEmptyViewModel() async {
        let viewModel = EditorViewModel()

        await #expect(throws: (any Error).self) {
            _ = try await viewModel.shareImage()
        }
    }
}
