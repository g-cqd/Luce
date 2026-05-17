import SwiftUI

/// Environment plumbing for `BeforeAfterToggleStyle`.
///
/// Default resolves to `DefaultBeforeAfterToggleStyle` so the initial
/// visual contract ships without call-site changes. Override at any
/// scope with `.beforeAfterToggleStyle(.automatic)` or
/// `.beforeAfterToggleStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var beforeAfterToggleStyle: AnyBeforeAfterToggleStyle = AnyBeforeAfterToggleStyle(
        DefaultBeforeAfterToggleStyle())
}

extension View {
    /// Apply a `BeforeAfterToggleStyle` to every `BeforeAfterToggle`.
    ///
    /// in this subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func beforeAfterToggleStyle(_ style: some BeforeAfterToggleStyle) -> some View {
        environment(\.beforeAfterToggleStyle, AnyBeforeAfterToggleStyle(style))
    }
}

extension BeforeAfterToggleStyle where Self == DefaultBeforeAfterToggleStyle {
    /// The system default — identical to not applying any
    /// `.beforeAfterToggleStyle` modifier.
    static var automatic: DefaultBeforeAfterToggleStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _BeforeAfterToggleStyleHost<S: BeforeAfterToggleStyle>: View {
    let style: S
    let configuration: BeforeAfterToggleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `BeforeAfterToggleStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyBeforeAfterToggleStyle: BeforeAfterToggleStyle {
    private let _body: @MainActor (BeforeAfterToggleStyleConfiguration) -> AnyView

    init<S: BeforeAfterToggleStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_BeforeAfterToggleStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
