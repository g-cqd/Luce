import SwiftUI

/// Environment plumbing for `PresetSaveModeSelectorStyle`.
///
/// Defaults to `DefaultPresetSaveModeSelectorStyle` so the initial
/// visual contract ships without call-site changes. Override at any
/// scope with `.presetSaveModeSelectorStyle(.automatic)` or
/// `.presetSaveModeSelectorStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var presetSaveModeSelectorStyle: any PresetSaveModeSelectorStyle = DefaultPresetSaveModeSelectorStyle()
}

extension View {
    /// Apply a `PresetSaveModeSelectorStyle` to every
    /// `PresetSaveModeSelector` in this subtree. Usage mirrors
    /// `.buttonStyle(.borderedProminent)`.
    func presetSaveModeSelectorStyle(_ style: some PresetSaveModeSelectorStyle) -> some View {
        environment(\.presetSaveModeSelectorStyle, style)
    }
}

extension PresetSaveModeSelectorStyle where Self == DefaultPresetSaveModeSelectorStyle {
    /// The system default — identical to not applying any
    /// `.presetSaveModeSelectorStyle` modifier.
    static var automatic: DefaultPresetSaveModeSelectorStyle { .init() }
}
