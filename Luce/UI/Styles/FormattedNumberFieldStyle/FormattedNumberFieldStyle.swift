import SwiftUI

/// Draws a `FormattedNumberField` given its semantic `Configuration`.
///
/// Modeled after SwiftUI's `TextFieldStyle`: the style receives a
/// pre-composed `TextField` as `configuration.body` and applies the
/// presentational chrome (font, color, container). Focus state,
/// keyboard type, and submission behavior stay shell-owned so a custom
/// style cannot accidentally drop them.
@MainActor @preconcurrency
protocol FormattedNumberFieldStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = FormattedNumberFieldStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
