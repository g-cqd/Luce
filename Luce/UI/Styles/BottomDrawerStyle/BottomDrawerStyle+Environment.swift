import SwiftUI

extension EnvironmentValues {
    @Entry var bottomDrawerStyle: AnyBottomDrawerStyle = AnyBottomDrawerStyle(
        DefaultBottomDrawerStyle())
}

extension View {
    /// Apply a `BottomDrawerStyle` to every `BottomDrawer` in this.
    ///
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func bottomDrawerStyle(_ style: some BottomDrawerStyle) -> some View {
        environment(\.bottomDrawerStyle, AnyBottomDrawerStyle(style))
    }
}

extension BottomDrawerStyle where Self == DefaultBottomDrawerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultBottomDrawerStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _BottomDrawerStyleHost<S: BottomDrawerStyle>: View {
    let style: S
    let configuration: BottomDrawerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `BottomDrawerStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyBottomDrawerStyle: BottomDrawerStyle {
    private let _body: @MainActor (BottomDrawerStyleConfiguration) -> AnyView

    init<S: BottomDrawerStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_BottomDrawerStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
