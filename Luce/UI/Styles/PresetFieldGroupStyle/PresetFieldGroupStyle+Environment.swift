import SwiftUI

/// Environment plumbing for `PresetFieldGroupStyle`.
///
/// Defaults to `DefaultPresetFieldGroupStyle` so every
/// `PresetFieldGroup` ships with a known-good visual. Override at any
/// scope with `.presetFieldGroupStyle(.automatic)` or
/// `.presetFieldGroupStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var presetFieldGroupStyle: AnyPresetFieldGroupStyle = AnyPresetFieldGroupStyle(
        DefaultPresetFieldGroupStyle())
}

extension View {
    /// Apply a `PresetFieldGroupStyle` to every `PresetFieldGroup` in.
    ///
    /// this subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func presetFieldGroupStyle(_ style: some PresetFieldGroupStyle) -> some View {
        environment(\.presetFieldGroupStyle, AnyPresetFieldGroupStyle(style))
    }
}

extension PresetFieldGroupStyle where Self == DefaultPresetFieldGroupStyle {
    /// The system default — identical to not applying any
    /// `.presetFieldGroupStyle` modifier.
    static var automatic: DefaultPresetFieldGroupStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _PresetFieldGroupStyleHost<S: PresetFieldGroupStyle>: View {
    let style: S
    let configuration: PresetFieldGroupStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PresetFieldGroupStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyPresetFieldGroupStyle: PresetFieldGroupStyle {
    private let _body: @MainActor (PresetFieldGroupStyleConfiguration) -> AnyView

    init<S: PresetFieldGroupStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_PresetFieldGroupStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
