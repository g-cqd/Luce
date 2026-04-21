import SwiftUI

extension EnvironmentValues {
    @Entry var fullscreenCanvasChromeStyle: any FullscreenCanvasChromeStyle = DefaultFullscreenCanvasChromeStyle()
}

extension View {
    /// Apply a `FullscreenCanvasChromeStyle` to every
    /// `FullscreenCanvasChrome` in this subtree.
    func fullscreenCanvasChromeStyle(_ style: some FullscreenCanvasChromeStyle) -> some View {
        environment(\.fullscreenCanvasChromeStyle, style)
    }
}

extension FullscreenCanvasChromeStyle where Self == DefaultFullscreenCanvasChromeStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFullscreenCanvasChromeStyle { .init() }
}
