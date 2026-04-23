import SwiftUI

/// Draws a `PresetSaveModeSelector` given its semantic `Configuration`.
///
/// Shaped like `SwiftUI.ButtonStyle`: `DynamicProperty` so a style's
/// `@Environment` / `@State` is re-evaluated on every render,
/// `typealias Configuration` so call sites never name the payload
/// type, and a single `makeBody(configuration:)` returning an opaque
/// view.
@MainActor @preconcurrency
protocol PresetSaveModeSelectorStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = PresetSaveModeSelectorStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
