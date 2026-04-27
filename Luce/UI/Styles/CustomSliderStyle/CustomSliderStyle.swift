import SwiftUI

/// Draws a `CustomSlider` given its semantic `Configuration`.
///
/// Modeled after SwiftUI's `ButtonStyle` / `TextFieldStyle`: the style
/// receives a fully geometry-resolved configuration (axis, length,
/// thumb offset, snap-tick offsets, drag state) and paints track + fill
/// + thumb + ticks. Behavior that must not be dropped — drag gesture,
/// hit-testing, value clamping, snap math — stays shell-owned.
@MainActor @preconcurrency
protocol CustomSliderStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = CustomSliderStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
