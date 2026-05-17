import SwiftUI

/// Paints the "Quality" section of the Export form.
///
/// Shell supplies
/// independent bindings for quality and bit-depth plus capability
/// flags; style owns section chrome, slider + picker layout, and
/// conditional row composition.
@MainActor @preconcurrency
protocol ExportQualityControlsStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ExportQualityControlsStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
