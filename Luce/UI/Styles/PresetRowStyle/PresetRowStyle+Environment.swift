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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any PresetRowStyle` alone would hide them.
private struct _PresetRowStyleHost<S: PresetRowStyle>: View {
    let style: S
    let configuration: PresetRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PresetRowStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
