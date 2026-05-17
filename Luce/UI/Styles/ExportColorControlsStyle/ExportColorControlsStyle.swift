import SwiftUI

/// Paints the "Color" section of the Export form.
///
/// Shell supplies
/// independent bindings plus a capability flag; style owns the
/// section chrome, picker shape, toggle layout, and the fallback-row
/// content for formats without color-space selection.
@MainActor @preconcurrency
protocol ExportColorControlsStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ExportColorControlsStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
