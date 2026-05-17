import SwiftUI

extension EnvironmentValues {
    @Entry var imageCanvasStyle: AnyImageCanvasStyle = AnyImageCanvasStyle(
        DefaultImageCanvasStyle())
}

extension View {
    /// Apply an `ImageCanvasStyle` to every `ImageCanvas` in this
    /// subtree.
    func imageCanvasStyle(_ style: some ImageCanvasStyle) -> some View {
        environment(\.imageCanvasStyle, AnyImageCanvasStyle(style))
    }
}

extension ImageCanvasStyle where Self == DefaultImageCanvasStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultImageCanvasStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ImageCanvasStyleHost<S: ImageCanvasStyle>: View {
    let style: S
    let configuration: ImageCanvasStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ImageCanvasStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyImageCanvasStyle: ImageCanvasStyle {
    private let _body: @MainActor (ImageCanvasStyleConfiguration) -> AnyView

    init<S: ImageCanvasStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ImageCanvasStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
