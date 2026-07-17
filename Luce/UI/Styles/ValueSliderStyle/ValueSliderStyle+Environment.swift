import SwiftUI

extension EnvironmentValues {
    @Entry var valueSliderStyle: AnyValueSliderStyle = AnyValueSliderStyle(
        DefaultValueSliderStyle())
}

extension View {
    /// Apply a `ValueSliderStyle` to every `ValueSlider` in this subtree.
    func valueSliderStyle(_ style: some ValueSliderStyle) -> some View {
        environment(\.valueSliderStyle, AnyValueSliderStyle(style))
    }
}

extension ValueSliderStyle where Self == DefaultValueSliderStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultValueSliderStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any ValueSliderStyle` alone would hide them.
private struct _ValueSliderStyleHost<S: ValueSliderStyle>: View {
    let style: S
    let configuration: ValueSliderStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ValueSliderStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyValueSliderStyle: ValueSliderStyle {
    private let _body: @MainActor (ValueSliderStyleConfiguration) -> AnyView

    init<S: ValueSliderStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ValueSliderStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
