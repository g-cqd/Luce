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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any FullscreenCanvasChromeStyle` alone would hide them.
private struct _FullscreenCanvasChromeStyleHost<S: FullscreenCanvasChromeStyle>: View {
    let style: S
    let configuration: FullscreenCanvasChromeStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `FullscreenCanvasChromeStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
