import SwiftUI

extension EnvironmentValues {
    @Entry var bottomDrawerStyle: AnyBottomDrawerStyle = AnyBottomDrawerStyle(
        DefaultBottomDrawerStyle())
}

extension View {
    /// Apply a `BottomDrawerStyle` to every `BottomDrawer` in this subtree.
    func bottomDrawerStyle(_ style: some BottomDrawerStyle) -> some View {
        environment(\.bottomDrawerStyle, AnyBottomDrawerStyle(style))
    }
}

extension BottomDrawerStyle where Self == DefaultBottomDrawerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultBottomDrawerStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any BottomDrawerStyle` alone would hide them.
private struct _BottomDrawerStyleHost<S: BottomDrawerStyle>: View {
    let style: S
    let configuration: BottomDrawerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `BottomDrawerStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
