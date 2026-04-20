import SwiftUI

/// Draws a `ValueSlider` given its semantic `Configuration`.
///
/// Modeled after SwiftUI's `ButtonStyle` / `TextFieldStyle`: the style
/// receives pre-composed slots (title label, inline field, native
/// slider) and assembles them. Behavior that must not be dropped —
/// reset-to-baseline on double-tap, baseline-cross haptics, clamp /
/// snap logic, accessibility adjustable action, context menu reset —
/// stays shell-owned.
@MainActor @preconcurrency
protocol ValueSliderStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ValueSliderStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
