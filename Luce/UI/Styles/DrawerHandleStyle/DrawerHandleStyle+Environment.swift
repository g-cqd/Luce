import SwiftUI

extension EnvironmentValues {
    @Entry var drawerHandleStyle: AnyDrawerHandleStyle = AnyDrawerHandleStyle(
        DefaultDrawerHandleStyle())
}

extension View {
    /// Apply a `DrawerHandleStyle` to every `DrawerHandle` in this.
    ///
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func drawerHandleStyle(_ style: some DrawerHandleStyle) -> some View {
        environment(\.drawerHandleStyle, AnyDrawerHandleStyle(style))
    }
}

extension DrawerHandleStyle where Self == DefaultDrawerHandleStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultDrawerHandleStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _DrawerHandleStyleHost<S: DrawerHandleStyle>: View {
    let style: S
    let configuration: DrawerHandleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `DrawerHandleStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyDrawerHandleStyle: DrawerHandleStyle {
    private let _body: @MainActor (DrawerHandleStyleConfiguration) -> AnyView

    init<S: DrawerHandleStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_DrawerHandleStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
