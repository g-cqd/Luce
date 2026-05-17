import SwiftUI

extension EnvironmentValues {
    @Entry var customSliderStyle: AnyCustomSliderStyle = AnyCustomSliderStyle(
        DefaultCustomSliderStyle())
}

extension View {
    /// Apply a `CustomSliderStyle` to every `CustomSlider` in this.
    ///
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func customSliderStyle(_ style: some CustomSliderStyle) -> some View {
        environment(\.customSliderStyle, AnyCustomSliderStyle(style))
    }
}

extension CustomSliderStyle where Self == DefaultCustomSliderStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultCustomSliderStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _CustomSliderStyleHost<S: CustomSliderStyle>: View {
    let style: S
    let configuration: CustomSliderStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `CustomSliderStyle` that preserves DynamicProperty.
///
/// installation for the underlying style. The environment and modifier
/// both wrap concrete styles in this automatically; call sites never
/// construct it directly.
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
