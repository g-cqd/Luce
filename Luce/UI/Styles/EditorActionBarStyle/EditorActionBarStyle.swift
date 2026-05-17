import SwiftUI

/// Paints the top-of-editor action bar.
///
/// The shell owns all visibility
/// guards, keyboard shortcuts, haptics, and destination callbacks; styles
/// only decide how the pre-composed `leading` / `trailing` groups are
/// arranged and chromed.
@MainActor @preconcurrency
protocol EditorActionBarStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = EditorActionBarStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
