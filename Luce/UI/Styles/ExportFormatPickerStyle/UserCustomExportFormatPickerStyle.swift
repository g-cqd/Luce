import SwiftUI

/// Slot for a designer-authored `ExportFormatPicker` variant.
///
/// # USER: craft your design here
///
/// Ideas: a segmented control (`.pickerStyle(.segmented)`) when format
/// count is small, a wrap-grid of labeled cards (icon + format name),
/// a horizontally scrolling chip row, or an accent-tinted menu button.
/// Stay in `tokens.*` so the variant participates in theme swaps.
struct UserCustomExportFormatPickerStyle: ExportFormatPickerStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        Section("Format") {
            Picker("Format", selection: configuration.selection) {
                ForEach(configuration.formats) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: configuration.selection.wrappedValue) { _, newFormat in
                configuration.onChange(newFormat)
            }
        }
    }
}
