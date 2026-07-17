import SwiftUI

extension EnvironmentValues {
    @Entry var presetFieldGroupStyle: AnyPresetFieldGroupStyle = AnyPresetFieldGroupStyle(
        DefaultPresetFieldGroupStyle())
}

extension View {
    /// Apply a `PresetFieldGroupStyle` to every `PresetFieldGroup` in this subtree.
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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any PresetFieldGroupStyle` alone would hide them.
private struct _PresetFieldGroupStyleHost<S: PresetFieldGroupStyle>: View {
    let style: S
    let configuration: PresetFieldGroupStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PresetFieldGroupStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
