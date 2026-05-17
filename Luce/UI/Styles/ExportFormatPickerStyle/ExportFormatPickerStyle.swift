import SwiftUI

/// Paints the "Format" section of the Export form.
///
/// Shell supplies the
/// selection binding, the available formats, and the reconcile hook;
/// style owns section chrome, the picker shape (menu / segmented /
/// grid), and typography.
@MainActor @preconcurrency
protocol ExportFormatPickerStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ExportFormatPickerStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
