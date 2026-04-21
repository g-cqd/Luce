import SwiftUI

extension EnvironmentValues {
    @Entry var exportFormatPickerStyle: any ExportFormatPickerStyle = DefaultExportFormatPickerStyle()
}

extension View {
    /// Apply an `ExportFormatPickerStyle` to every
    /// `ExportFormatPicker` in this subtree.
    func exportFormatPickerStyle(_ style: some ExportFormatPickerStyle) -> some View {
        environment(\.exportFormatPickerStyle, style)
    }
}

extension ExportFormatPickerStyle where Self == DefaultExportFormatPickerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportFormatPickerStyle { .init() }
}
