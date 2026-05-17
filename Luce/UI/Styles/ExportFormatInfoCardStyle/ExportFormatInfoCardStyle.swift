import SwiftUI

/// Paints the informational "Format Information" section of the Export.
///
/// form. Shell supplies pre-resolved capability strings; style owns the
/// section header, row layout, typography, and any chrome (grid / list /
/// inline variants).
@MainActor @preconcurrency
protocol ExportFormatInfoCardStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ExportFormatInfoCardStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
