import SwiftUI

/// Inputs supplied by the `ExportFormatPicker` shell to its style.
///
/// `selection` is a two-way binding; the style is responsible for
/// mutating it. `onChange` fires after a user-driven mutation so the
/// presenter can reconcile dependent settings.
struct ExportFormatPickerStyleConfiguration {
    let selection: Binding<ExportFormat>
    let formats: [ExportFormat]
    let onChange: (ExportFormat) -> Void
}
