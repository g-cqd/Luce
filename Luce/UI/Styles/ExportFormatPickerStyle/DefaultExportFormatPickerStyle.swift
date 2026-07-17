import SwiftUI

/// `Form` "Format" section wrapping a menu-style `Picker`. `onChange`
/// is forwarded so the presenter can reconcile dependent settings
/// (e.g. JPEG → enable quality slider, DNG → disable color picker).
struct DefaultExportFormatPickerStyle: ExportFormatPickerStyle {
    func makeBody(configuration: Configuration) -> some View {
        Section("Format") {
            Picker("Format", selection: configuration.selection) {
                ForEach(configuration.formats) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .onChange(of: configuration.selection.wrappedValue) { _, newFormat in
                configuration.onChange(newFormat)
            }
        }
    }
}

private struct _ExportFormatPickerPreviewHost: View {
    @State var selection: ExportFormat = .jpeg
    var body: some View {
        Form {
            DefaultExportFormatPickerStyle().makeBody(
                configuration: ExportFormatPickerStyleConfiguration(
                    selection: $selection,
                    formats: ExportFormat.allCases,
                    onChange: { _ in }
                ))
        }
    }
}

#Preview("ExportFormatPicker · light") {
    _ExportFormatPickerPreviewHost()
}

#Preview("ExportFormatPicker · dark") {
    _ExportFormatPickerPreviewHost()
        .preferredColorScheme(.dark)
}
