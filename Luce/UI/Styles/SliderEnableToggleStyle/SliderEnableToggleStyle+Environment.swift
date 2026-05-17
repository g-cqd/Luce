import SwiftUI

/// Environment plumbing for `SliderEnableToggleStyle`.
///
/// Defaults to `DefaultSliderEnableToggleStyle` so the initial visual
/// contract ships without call-site changes. Override at any scope
/// with `.sliderEnableToggleStyle(.automatic)` or
/// `.sliderEnableToggleStyle(MyStyle())`.
///
/// ## Why the type erasure is non-trivial
///
/// Storing the style as `any SliderEnableToggleStyle` in the
/// environment boxes it as an existential. SwiftUI's graph walker
/// can't reach through the existential to install the style's own
/// `@Environment` / `@State` / `@Observable` wrappers — so any
/// `DynamicProperty` inside a style struct would silently read default
/// values and trigger runtime warnings.
///
/// The fix is a concrete-typed wrapper (`AnySliderEnableToggleStyle`)
/// that routes every `makeBody(configuration:)` call through a
/// generic host view (`_SliderEnableToggleStyleHost<S>`). Because `S`
/// is a concrete generic parameter inside the host, SwiftUI's
/// reflection-based installer sees the style's DynamicProperty fields
/// and installs them on the view graph — same mechanism Apple uses
/// for built-in style protocols, minus the private `_makeView`
/// compiler hook.
extension EnvironmentValues {
    @Entry var sliderEnableToggleStyle: AnySliderEnableToggleStyle = AnySliderEnableToggleStyle(
        DefaultSliderEnableToggleStyle())
}

extension View {
    /// Apply a `SliderEnableToggleStyle` to every `SliderEnableToggle`.
    ///
    /// in this subtree. Usage mirrors
    /// `.buttonStyle(.borderedProminent)`.
    func sliderEnableToggleStyle(_ style: some SliderEnableToggleStyle) -> some View {
        environment(\.sliderEnableToggleStyle, AnySliderEnableToggleStyle(style))
    }
}

extension SliderEnableToggleStyle where Self == DefaultSliderEnableToggleStyle {
    /// The system default — identical to not applying any
    /// `.sliderEnableToggleStyle` modifier.
    static var automatic: DefaultSliderEnableToggleStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Stored as a `let` (not a property
/// wrapper) because `DynamicProperty` installation recurses into any
/// field whose type conforms to `DynamicProperty`, and
/// `SliderEnableToggleStyle` inherits that conformance.
private struct _SliderEnableToggleStyleHost<S: SliderEnableToggleStyle>: View {
    let style: S
    let configuration: SliderEnableToggleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `SliderEnableToggleStyle` that preserves.
///
/// DynamicProperty installation for the underlying style. Construct
/// by wrapping any concrete style; the environment and modifier both
/// do this automatically.
struct AnySliderEnableToggleStyle: SliderEnableToggleStyle {
    private let _body: @MainActor (SliderEnableToggleStyleConfiguration) -> AnyView

    init<S: SliderEnableToggleStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_SliderEnableToggleStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
