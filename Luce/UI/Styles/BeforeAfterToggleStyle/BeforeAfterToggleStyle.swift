import SwiftUI

/// Draws a `BeforeAfterToggle` given its semantic `Configuration`.
///
/// Mirrors `SwiftUI.ButtonStyle` in shape: `DynamicProperty` so a
/// style's `@Environment` / `@State` is re-evaluated, `typealias
/// Configuration` so call sites never name the payload type, and
/// `makeBody` returning an opaque view.
@MainActor @preconcurrency
protocol BeforeAfterToggleStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = BeforeAfterToggleStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
