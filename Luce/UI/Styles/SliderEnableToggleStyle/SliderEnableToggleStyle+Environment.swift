import SwiftUI

/// Environment plumbing for `SliderEnableToggleStyle`.
///
/// Defaults to `DefaultSliderEnableToggleStyle` so the initial visual
/// contract ships without call-site changes. Override at any scope
/// with `.sliderEnableToggleStyle(.automatic)` or
/// `.sliderEnableToggleStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var sliderEnableToggleStyle: any SliderEnableToggleStyle = DefaultSliderEnableToggleStyle()
}

extension View {
    /// Apply a `SliderEnableToggleStyle` to every `SliderEnableToggle`
    /// in this subtree. Usage mirrors
    /// `.buttonStyle(.borderedProminent)`.
    func sliderEnableToggleStyle(_ style: some SliderEnableToggleStyle) -> some View {
        environment(\.sliderEnableToggleStyle, style)
    }
}

extension SliderEnableToggleStyle where Self == DefaultSliderEnableToggleStyle {
    /// The system default — identical to not applying any
    /// `.sliderEnableToggleStyle` modifier.
    static var automatic: DefaultSliderEnableToggleStyle { .init() }
}
