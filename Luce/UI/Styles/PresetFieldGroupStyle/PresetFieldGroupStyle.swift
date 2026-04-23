import SwiftUI

/// Draws a `PresetFieldGroup` — a disclosure group of toggle rows that
/// include/exclude adjustment parameters when saving a preset.
///
/// Shaped like `SwiftUI.ButtonStyle`: `DynamicProperty` so a style's
/// `@Environment` / `@State` is re-evaluated on every render,
/// `typealias Configuration` so call sites never name the payload
/// type, and a single `makeBody(configuration:)` returning an opaque
/// view.
@MainActor @preconcurrency
protocol PresetFieldGroupStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = PresetFieldGroupStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
