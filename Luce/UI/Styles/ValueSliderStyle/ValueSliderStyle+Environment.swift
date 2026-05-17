import SwiftUI

extension EnvironmentValues {
    @Entry var valueSliderStyle: AnyValueSliderStyle = AnyValueSliderStyle(
        DefaultValueSliderStyle())
}

extension View {
    /// Apply a `ValueSliderStyle` to every `ValueSlider` in this.
    ///
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func valueSliderStyle(_ style: some ValueSliderStyle) -> some View {
        environment(\.valueSliderStyle, AnyValueSliderStyle(style))
    }
}

extension ValueSliderStyle where Self == DefaultValueSliderStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultValueSliderStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ValueSliderStyleHost<S: ValueSliderStyle>: View {
    let style: S
    let configuration: ValueSliderStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ValueSliderStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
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
