import SwiftUI

extension EnvironmentValues {
    @Entry var exportColorControlsStyle: any ExportColorControlsStyle = DefaultExportColorControlsStyle()
}

extension View {
    /// Apply an `ExportColorControlsStyle` to every
    /// `ExportColorControls` in this subtree.
    func exportColorControlsStyle(_ style: some ExportColorControlsStyle) -> some View {
        environment(\.exportColorControlsStyle, style)
    }
}

extension ExportColorControlsStyle where Self == DefaultExportColorControlsStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportColorControlsStyle { .init() }
}
