import SwiftUI

extension EnvironmentValues {
    @Entry var exportFormatInfoCardStyle: any ExportFormatInfoCardStyle = DefaultExportFormatInfoCardStyle()
}

extension View {
    /// Apply an `ExportFormatInfoCardStyle` to every
    /// `ExportFormatInfoCard` in this subtree.
    func exportFormatInfoCardStyle(_ style: some ExportFormatInfoCardStyle) -> some View {
        environment(\.exportFormatInfoCardStyle, style)
    }
}

extension ExportFormatInfoCardStyle where Self == DefaultExportFormatInfoCardStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportFormatInfoCardStyle { .init() }
}
