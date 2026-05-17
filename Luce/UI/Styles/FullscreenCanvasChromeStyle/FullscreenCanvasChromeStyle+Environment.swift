import SwiftUI

extension EnvironmentValues {
    @Entry var fullscreenCanvasChromeStyle: AnyFullscreenCanvasChromeStyle =
        AnyFullscreenCanvasChromeStyle(DefaultFullscreenCanvasChromeStyle())
}

extension View {
    /// Apply a `FullscreenCanvasChromeStyle` to every
    /// `FullscreenCanvasChrome` in this subtree.
    func fullscreenCanvasChromeStyle(_ style: some FullscreenCanvasChromeStyle) -> some View {
        environment(\.fullscreenCanvasChromeStyle, AnyFullscreenCanvasChromeStyle(style))
    }
}

extension FullscreenCanvasChromeStyle where Self == DefaultFullscreenCanvasChromeStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFullscreenCanvasChromeStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _FullscreenCanvasChromeStyleHost<S: FullscreenCanvasChromeStyle>: View {
    let style: S
    let configuration: FullscreenCanvasChromeStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `FullscreenCanvasChromeStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyFullscreenCanvasChromeStyle: FullscreenCanvasChromeStyle {
    private let _body: @MainActor (FullscreenCanvasChromeStyleConfiguration) -> AnyView

    init<S: FullscreenCanvasChromeStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_FullscreenCanvasChromeStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
