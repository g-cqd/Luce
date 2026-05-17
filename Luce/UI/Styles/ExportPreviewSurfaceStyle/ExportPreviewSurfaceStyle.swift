import SwiftUI

/// Paints the live export-preview section of the Export form.
///
/// Shell
/// passes the current `CGImage?`; style owns the frame, corner rounding,
/// placeholder, and the `Form`-embedding chrome
/// (`listRowInsets` / `listRowBackground`).
@MainActor @preconcurrency
protocol ExportPreviewSurfaceStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ExportPreviewSurfaceStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
