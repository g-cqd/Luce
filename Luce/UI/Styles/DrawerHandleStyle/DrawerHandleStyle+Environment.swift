import SwiftUI

extension EnvironmentValues {
    @Entry var drawerHandleStyle: AnyDrawerHandleStyle = AnyDrawerHandleStyle(
        DefaultDrawerHandleStyle())
}

extension View {
    /// Apply a `DrawerHandleStyle` to every `DrawerHandle` in this subtree.
    func drawerHandleStyle(_ style: some DrawerHandleStyle) -> some View {
        environment(\.drawerHandleStyle, AnyDrawerHandleStyle(style))
    }
}

extension DrawerHandleStyle where Self == DefaultDrawerHandleStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultDrawerHandleStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any DrawerHandleStyle` alone would hide them.
private struct _DrawerHandleStyleHost<S: DrawerHandleStyle>: View {
    let style: S
    let configuration: DrawerHandleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `DrawerHandleStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
