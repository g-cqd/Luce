import SwiftUI

extension EnvironmentValues {
    @Entry var imageCanvasStyle: any ImageCanvasStyle = DefaultImageCanvasStyle()
}

extension View {
    /// Apply an `ImageCanvasStyle` to every `ImageCanvas` in this
    /// subtree.
    func imageCanvasStyle(_ style: some ImageCanvasStyle) -> some View {
        environment(\.imageCanvasStyle, style)
    }
}

extension ImageCanvasStyle where Self == DefaultImageCanvasStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultImageCanvasStyle { .init() }
}
