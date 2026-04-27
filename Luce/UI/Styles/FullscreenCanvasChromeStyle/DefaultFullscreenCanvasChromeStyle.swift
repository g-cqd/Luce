import SwiftUI

/// Phase-2 baseline — reproduces the pre-refactor `FullscreenCanvasChrome`
/// body verbatim: top-trailing exit button with a `.title3` glyph in a
/// 44×44 tap target, Liquid Glass circle background, default-padded from
/// the safe-area edge, crossfading on visibility changes over
/// `tokens.duration.medium` (0.20s), with a full-bleed black backdrop.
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
