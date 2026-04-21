import SwiftUI

extension EnvironmentValues {
    @Entry var exportPreviewSurfaceStyle: any ExportPreviewSurfaceStyle = DefaultExportPreviewSurfaceStyle()
}

extension View {
    /// Apply an `ExportPreviewSurfaceStyle` to every
    /// `ExportPreviewSurface` in this subtree.
    func exportPreviewSurfaceStyle(_ style: some ExportPreviewSurfaceStyle) -> some View {
        environment(\.exportPreviewSurfaceStyle, style)
    }
}

extension ExportPreviewSurfaceStyle where Self == DefaultExportPreviewSurfaceStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportPreviewSurfaceStyle { .init() }
}
