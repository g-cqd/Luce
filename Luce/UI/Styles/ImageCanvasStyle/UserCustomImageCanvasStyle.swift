import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ImageCanvas
// Path:           Luce/Views/Components/ImageCanvas.swift
// Style kind:     container (canvas chrome; image transform is shell-owned)
// Configuration semantic fields:
//   - image: CGImage?
//   - hqImage: CGImage?
//   - hqNormalizedRect: CGRect          ([0,1]² in base content coords)
//   - baseFrame: CGRect                 (viewport-fitted, pre-transform)
//   - effectiveZoom: CGFloat            (apply as .scaleEffect)
//   - displayedOffset: CGSize           (apply as .offset)
//   - onOpenPhotoPicker: (() -> Void)?
// Env reads needed in styles:
//   \.designTokens (UserCustom only; default style is token-free)
// Accessibility contract (shell-owned):
//   - traits: .updatesFrequently on the canvas; tap/pinch handlers on shell
// Tokens used in default style (before/after):
//   - background Color.black          → literal (Tier-1 token cleanup)
//   - HQ crossfade duration 0.18s     → literal (tuned to HQ refresh cadence)
// Invariants not to move into styles:
//   - The HQ-render pipeline invalidates based on the shell's zoom /
//     offset / baseFrame math. Mutating any of those inside a style
//     desyncs invalidation → visible tearing on zoom. Apply
//     effectiveZoom / displayedOffset EXACTLY as supplied.
//   - Base image frame MUST equal baseFrame (viewport-fitted, not
//     .aspectRatio + .frame — their layout outputs differ by fractional
//     points).
//   - Tap / pinch / pan gestures live on the shell overlay; styles
//     must not attach gestures that would steal those events.
// Variants to author (Phase 5):
//   - .vignette     # USER: radial darkening instead of flat black
//   - .checker      # USER: checkerboard for transparent PNGs
//   - .paper        # USER: tokens.colors.surface grainy backdrop
//   - .slowHQ       # USER: tokens.duration.slow HQ crossfade
//   - .playfulEmpty # USER: illustrated empty state
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [empty-with-picker, empty-no-picker, loaded, loaded+HQ]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ImageCanvas` variant.
///
/// # USER: craft your design here
///
/// Ideas: a subtle radial vignette instead of a flat black background,
/// a checkerboard pattern for transparent PNGs, a grainy paper-like
/// backdrop driven by `tokens.colors.surface`, a slower cross-fade
/// transition for HQ overlays, or a more playful empty state with an
/// illustrated placeholder. **Do not** mutate the base image's
/// frame / `scaleEffect` / `offset` — those are shell-computed and
/// the HQ-render viewport invalidation depends on them matching the
/// shell's math exactly.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomImageCanvasStyle: ImageCanvasStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            ZStack {
                tokens.colors.surface

                if let image = configuration.image {
                    let baseFrame = configuration.baseFrame
                    let dynamicRange: Image.DynamicRange = configuration.isHDR ? .high : .standard

                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .allowedDynamicRange(dynamicRange)
                            .frame(width: baseFrame.width, height: baseFrame.height)

                        if let hqImage = configuration.hqImage {
                            let rect = configuration.hqNormalizedRect
                            Image(decorative: hqImage, scale: 1)
                                .resizable()
                                .allowedDynamicRange(dynamicRange)
                                .frame(
                                    width: baseFrame.width * rect.width,
                                    height: baseFrame.height * rect.height
                                )
                                .offset(
                                    x: baseFrame.width * rect.minX,
                                    y: baseFrame.height * rect.minY
                                )
                                .transition(
                                    .opacity.animation(.easeInOut(duration: tokens.duration.slow)))
                        }
                    }
                    .frame(width: baseFrame.width, height: baseFrame.height)
                    .scaleEffect(configuration.effectiveZoom)
                    .offset(configuration.displayedOffset)
                } else {
                    ContentUnavailableView {
                        Label("No Image", systemImage: "photo.artframe")
                    } description: {
                        Text("Load a photo to begin editing")
                            .foregroundStyle(tokens.colors.textSecondary)
                    } actions: {
                        if let onOpenPhotoPicker = configuration.onOpenPhotoPicker {
                            Button("Open Photo Library") { onOpenPhotoPicker() }
                                .buttonStyle(.borderedProminent)
                                .tint(tokens.colors.accent)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · empty") {
        UserCustomImageCanvasStyle().makeBody(
            configuration: ImageCanvasStyleConfiguration(
                image: nil,
                hqImage: nil,
                hqNormalizedRect: .zero,
                baseFrame: .zero,
                effectiveZoom: 1,
                displayedOffset: .zero,
                onOpenPhotoPicker: {},
                isHDR: false
            ))
    }

    #Preview("UserCustom · empty, no picker") {
        UserCustomImageCanvasStyle().makeBody(
            configuration: ImageCanvasStyleConfiguration(
                image: nil,
                hqImage: nil,
                hqNormalizedRect: .zero,
                baseFrame: .zero,
                effectiveZoom: 1,
                displayedOffset: .zero,
                onOpenPhotoPicker: nil,
                isHDR: false
            ))
    }

#endif
