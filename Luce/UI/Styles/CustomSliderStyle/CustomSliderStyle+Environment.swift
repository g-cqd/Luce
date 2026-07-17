import SwiftUI

extension EnvironmentValues {
    @Entry var customSliderStyle: AnyCustomSliderStyle = AnyCustomSliderStyle(
        DefaultCustomSliderStyle())
}

extension View {
    /// Apply a `CustomSliderStyle` to every `CustomSlider` in this subtree.
    func customSliderStyle(_ style: some CustomSliderStyle) -> some View {
        environment(\.customSliderStyle, AnyCustomSliderStyle(style))
    }
}

extension CustomSliderStyle where Self == DefaultCustomSliderStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultCustomSliderStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any CustomSliderStyle` alone would hide them.
private struct _CustomSliderStyleHost<S: CustomSliderStyle>: View {
    let style: S
    let configuration: CustomSliderStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `CustomSliderStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyCustomSliderStyle: CustomSliderStyle {
    private let _body: @MainActor (CustomSliderStyleConfiguration) -> AnyView

    init<S: CustomSliderStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_CustomSliderStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
