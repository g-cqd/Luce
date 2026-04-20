import SwiftUI

extension EnvironmentValues {
    @Entry var valueSliderStyle: any ValueSliderStyle = DefaultValueSliderStyle()
}

extension View {
    /// Apply a `ValueSliderStyle` to every `ValueSlider` in this
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func valueSliderStyle(_ style: some ValueSliderStyle) -> some View {
        environment(\.valueSliderStyle, style)
    }
}

extension ValueSliderStyle where Self == DefaultValueSliderStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultValueSliderStyle { .init() }
}
