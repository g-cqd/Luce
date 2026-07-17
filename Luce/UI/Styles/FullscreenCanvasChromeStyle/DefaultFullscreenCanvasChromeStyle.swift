import SwiftUI

/// Top-trailing exit button (44pt tap target, Liquid Glass circle
/// backing) over a full-bleed black canvas. Visibility changes
/// crossfade over `tokens.duration.medium`; Reduce Motion disables
/// the transition.
struct DefaultFullscreenCanvasChromeStyle: FullscreenCanvasChromeStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        ZStack(alignment: .topTrailing) {
            configuration.canvas

            if configuration.isChromeVisible {
                Button(action: configuration.onExitFullscreen) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .glassEffect(in: .circle)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Exit Fullscreen")
                .padding()
                .transition(.opacity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea()
        .animation(
            configuration.reduceMotion
                ? nil
                : .easeInOut(duration: tokens.duration.medium),
            value: configuration.isChromeVisible
        )
    }
}

#Preview("FullscreenCanvasChrome · visible") {
    DefaultFullscreenCanvasChromeStyle().makeBody(
        configuration: FullscreenCanvasChromeStyleConfiguration(
            canvas: AnyView(
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.teal, .orange], startPoint: .topLeading,
                            endPoint: .bottomTrailing))
            ),
            isChromeVisible: true,
            reduceMotion: false,
            onExitFullscreen: {}
        ))
}

#Preview("FullscreenCanvasChrome · hidden") {
    DefaultFullscreenCanvasChromeStyle().makeBody(
        configuration: FullscreenCanvasChromeStyleConfiguration(
            canvas: AnyView(
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.teal, .orange], startPoint: .topLeading,
                            endPoint: .bottomTrailing))
            ),
            isChromeVisible: false,
            reduceMotion: false,
            onExitFullscreen: {}
        ))
}
