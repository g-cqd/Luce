import SwiftUI

/// Environment plumbing for `PresetFieldGroupStyle`.
///
/// Defaults to `DefaultPresetFieldGroupStyle` so every
/// `PresetFieldGroup` ships with a known-good visual. Override at any
/// scope with `.presetFieldGroupStyle(.automatic)` or
/// `.presetFieldGroupStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var presetFieldGroupStyle: any PresetFieldGroupStyle = DefaultPresetFieldGroupStyle()
}

extension View {
    /// Apply a `PresetFieldGroupStyle` to every `PresetFieldGroup` in
    /// this subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func presetFieldGroupStyle(_ style: some PresetFieldGroupStyle) -> some View {
        environment(\.presetFieldGroupStyle, style)
    }
}

extension PresetFieldGroupStyle where Self == DefaultPresetFieldGroupStyle {
    /// The system default — identical to not applying any
    /// `.presetFieldGroupStyle` modifier.
    static var automatic: DefaultPresetFieldGroupStyle { .init() }
}
