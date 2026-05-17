import SwiftUI

/// Paints the Fast Preview toolbar toggle.
///
/// The shell pre-composes no view
/// content — the toggle is simple enough that styles build the entire
/// affordance (typically a `Button` with a nested `ButtonStyle` for press
/// feedback).
@MainActor @preconcurrency
protocol FastPreviewToggleStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = FastPreviewToggleStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
