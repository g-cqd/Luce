import SwiftUI

extension EnvironmentValues {
    @Entry var presetSaveModeSelectorStyle: AnyPresetSaveModeSelectorStyle =
        AnyPresetSaveModeSelectorStyle(DefaultPresetSaveModeSelectorStyle())
}

extension View {
    /// Apply a `PresetSaveModeSelectorStyle` to every `PresetSaveModeSelector`
    /// in this subtree.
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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any PresetSaveModeSelectorStyle` alone would hide them.
private struct _PresetSaveModeSelectorStyleHost<S: PresetSaveModeSelectorStyle>: View {
    let style: S
    let configuration: PresetSaveModeSelectorStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PresetSaveModeSelectorStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
