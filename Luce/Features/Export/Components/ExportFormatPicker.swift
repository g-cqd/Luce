import SwiftUI

/// `Form` section hosting the output-format picker.
///
/// Pure, presentational — owns no state. The caller passes a binding for the
/// current format, the list of formats to offer, and an `onChange` hook that
/// the presenter uses to reconcile dependent settings (bit-depth, color
/// space, quality) when the format changes.
struct ExportFormatPicker: View {

    @Binding var selection: ExportFormat
    let formats: [ExportFormat]
    let onChange: (ExportFormat) -> Void

    var body: some View {
        Section("Format") {
            Picker("Format", selection: $selection) {
                ForEach(formats) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .onChange(of: selection) { _, newFormat in
                onChange(newFormat)
            }
        }
    }
}
