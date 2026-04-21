import SwiftUI

extension EnvironmentValues {
    @Entry var presetRowStyle: any PresetRowStyle = DefaultPresetRowStyle()
}

extension View {
    /// Apply a `PresetRowStyle` to every `PresetRow` in this subtree.
    func presetRowStyle(_ style: some PresetRowStyle) -> some View {
        environment(\.presetRowStyle, style)
    }
}

extension PresetRowStyle where Self == DefaultPresetRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultPresetRowStyle { .init() }
}
