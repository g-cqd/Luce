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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any ImageCanvasStyle` alone would hide them.
private struct _ImageCanvasStyleHost<S: ImageCanvasStyle>: View {
    let style: S
    let configuration: ImageCanvasStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ImageCanvasStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
