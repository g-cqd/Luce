import SwiftUI

/// `Form` section hosting the output-format picker.
///
/// Owns no state —
/// flattens its inputs into an `ExportFormatPickerStyleConfiguration`
/// and delegates all chrome (section, picker shape, change handling)
/// to the ambient `ExportFormatPickerStyle`.
struct ExportFormatPicker: View {
    @Binding var selection: ExportFormat
    let formats: [ExportFormat]
    let onChange: (ExportFormat) -> Void

    @Environment(\.exportFormatPickerStyle) private var style

    var body: some View {
        let configuration = ExportFormatPickerStyleConfiguration(
            selection: $selection,
            formats: formats,
            onChange: onChange
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
