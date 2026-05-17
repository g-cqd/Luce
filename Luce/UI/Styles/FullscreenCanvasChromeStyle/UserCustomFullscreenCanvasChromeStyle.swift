import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      FullscreenCanvasChrome
// Path:           Luce/Features/Editor/Fullscreen/FullscreenCanvasChrome.swift
// Style kind:     container (canvas slot + chrome overlay)
// Configuration semantic fields:
//   - canvas: AnyView              (ImageCanvas + tap/viewport callbacks)
//   - isChromeVisible: Bool
//   - reduceMotion: Bool
//   - onExitFullscreen: () -> Void
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Exit Fullscreen" on exit button
//   - traits: .isButton
// Tokens used in default style (before/after):
//   - crossfade duration            → tokens.duration.medium
//   - exit glyph 44×44 / .title3    → literal (HIG tap target)
// Invariants not to move into styles:
//   - Auto-hide timer lives on ChromeController (shell); styles never
//     own isChromeVisible mutation.
//   - Tap-to-toggle is attached on the ImageCanvas tap handler in the
//     shell — styles must not re-attach gestures that would steal taps.
//   - .ignoresSafeArea and status-bar hiding are shell-owned lifecycle.
// Variants to author (Phase 5):
//   - .pillExit     # USER: labeled pill top-leading
//   - .lightRoom    # USER: non-black backdrop via tokens.colors.surface
//   - .scaleFade    # USER: scale+fade transition
//   - .vignette     # USER: gradient darkening at corners when visible
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [chrome-visible, chrome-hidden]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `FullscreenCanvasChrome` variant.
///
/// # USER: craft your design here
///
/// Ideas: exit affordance as a text-labeled pill ("Exit" + chevron)
/// hugging the top-leading edge, a non-black backdrop driven by
/// `tokens.colors.surface` for a "light room" feel, a scale+fade
/// transition instead of plain opacity, or a gradient vignette that
/// darkens the canvas corners when chrome is visible. Stay in
/// `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomFullscreenCanvasChromeStyle: FullscreenCanvasChromeStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            ZStack(alignment: .topLeading) {
                configuration.canvas

                if configuration.isChromeVisible {
                    Button(action: configuration.onExitFullscreen) {
                        HStack(spacing: tokens.spacing.xs) {
                            Image(systemName: "chevron.down")
                            Text("Exit")
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, tokens.spacing.m)
                        .padding(.vertical, tokens.spacing.s)
                        .glassEffect(in: .capsule)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Exit Fullscreen")
                    .padding()
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .background(tokens.colors.surface.ignoresSafeArea())
            .ignoresSafeArea()
            .animation(
                configuration.reduceMotion
                    ? nil
                    : .easeInOut(duration: tokens.duration.medium),
                value: configuration.isChromeVisible
            )
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · visible") {
        UserCustomFullscreenCanvasChromeStyle().makeBody(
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

    #Preview("UserCustom · hidden") {
        UserCustomFullscreenCanvasChromeStyle().makeBody(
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

#endif
