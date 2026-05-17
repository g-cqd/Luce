import SwiftUI

/// Environment plumbing for `PresetSaveModeSelectorStyle`.
///
/// Defaults to `DefaultPresetSaveModeSelectorStyle` so the initial
/// visual contract ships without call-site changes. Override at any
/// scope with `.presetSaveModeSelectorStyle(.automatic)` or
/// `.presetSaveModeSelectorStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var presetSaveModeSelectorStyle: AnyPresetSaveModeSelectorStyle =
        AnyPresetSaveModeSelectorStyle(DefaultPresetSaveModeSelectorStyle())
}

extension View {
    /// Apply a `PresetSaveModeSelectorStyle` to every.
    ///
    /// `PresetSaveModeSelector` in this subtree. Usage mirrors
    /// `.buttonStyle(.borderedProminent)`.
    func presetSaveModeSelectorStyle(_ style: some PresetSaveModeSelectorStyle) -> some View {
        environment(\.presetSaveModeSelectorStyle, AnyPresetSaveModeSelectorStyle(style))
    }
}

extension PresetSaveModeSelectorStyle where Self == DefaultPresetSaveModeSelectorStyle {
    /// The system default — identical to not applying any
    /// `.presetSaveModeSelectorStyle` modifier.
    static var automatic: DefaultPresetSaveModeSelectorStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _PresetSaveModeSelectorStyleHost<S: PresetSaveModeSelectorStyle>: View {
    let style: S
    let configuration: PresetSaveModeSelectorStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PresetSaveModeSelectorStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyPresetSaveModeSelectorStyle: PresetSaveModeSelectorStyle {
    private let _body: @MainActor (PresetSaveModeSelectorStyleConfiguration) -> AnyView

    init<S: PresetSaveModeSelectorStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_PresetSaveModeSelectorStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
