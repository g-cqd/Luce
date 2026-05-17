import SwiftUI

extension EnvironmentValues {
    @Entry var presetRowStyle: AnyPresetRowStyle = AnyPresetRowStyle(DefaultPresetRowStyle())
}

extension View {
    /// Apply a `PresetRowStyle` to every `PresetRow` in this subtree.
    func presetRowStyle(_ style: some PresetRowStyle) -> some View {
        environment(\.presetRowStyle, AnyPresetRowStyle(style))
    }
}

extension PresetRowStyle where Self == DefaultPresetRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultPresetRowStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _PresetRowStyleHost<S: PresetRowStyle>: View {
    let style: S
    let configuration: PresetRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PresetRowStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyPresetRowStyle: PresetRowStyle {
    private let _body: @MainActor (PresetRowStyleConfiguration) -> AnyView

    init<S: PresetRowStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_PresetRowStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
