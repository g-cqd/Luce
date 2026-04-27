import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor
/// `ExportFormatPicker.body` verbatim: a `Form` section titled
/// "Format" wrapping a menu-style `Picker` whose options enumerate the
/// supplied `formats`. `onChange` is forwarded so the presenter can
/// reconcile dependent settings.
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
