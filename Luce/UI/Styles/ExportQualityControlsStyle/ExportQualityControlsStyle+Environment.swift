import SwiftUI

extension EnvironmentValues {
    @Entry var exportQualityControlsStyle: any ExportQualityControlsStyle = DefaultExportQualityControlsStyle()
}

extension View {
    /// Apply an `ExportQualityControlsStyle` to every
    /// `ExportQualityControls` in this subtree.
    func exportQualityControlsStyle(_ style: some ExportQualityControlsStyle) -> some View {
        environment(\.exportQualityControlsStyle, style)
    }
}

extension ExportQualityControlsStyle where Self == DefaultExportQualityControlsStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportQualityControlsStyle { .init() }
}
