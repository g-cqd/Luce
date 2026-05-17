import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      CustomSlider (generic over BinaryFloatingPoint)
// Path:           Luce/UI/Primitives/CustomSlider.swift
// Style kind:     visual (geometry-resolved configuration)
// Configuration semantic fields:
//   - progress: Double           (0…1, axis-independent)
//   - axis: Axis                 (.horizontal / .vertical)
//   - isDragging: Bool           (drag-in-flight)
//   - length: CGFloat            (axis length, points)
//   - thickness: CGFloat         (perpendicular, points)
//   - thumbOffset: CGFloat       (already inverted for vertical)
//   - snapOffsets: [CGFloat]     (tick positions, already inverted)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - .adjustable trait + label / value / increment-decrement live on
//     the shell. Styles must not add their own AX traits to the thumb.
// Tokens used in default style (before/after):
//   - track thickness 4–6 → tokens.spacing.xs
//   - thumb diameter ~22  → tokens.spacing.xl
//   - accent fill         → tokens.colors.accent
//   - track muted         → tokens.colors.textSecondary @ 0.25
// Invariants not to move into styles:
//   - Drag gesture, hit-testing, snap math, value clamping, axis
//     direction inversion: ALL shell-owned. Styles only paint.
//   - Tick positions are pre-resolved. Don't re-derive from `progress`.
//   - `isDragging` is shell-driven; styles must read, not write.
// Variants to author (Phase 5):
//   - .pillTicked    # USER: tall pill thumb + always-visible ticks
//   - .gradientFill  # USER: progress fill uses an accent gradient
//   - .glowingThumb  # USER: thumb glows when isDragging
//   - .indented      # USER: track is an inset shadow rather than a fill
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - Axis: [horizontal, vertical]
//   - States: [at-zero, mid-progress, at-max, dragging, with-ticks]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `CustomSlider` variant.
///
/// # USER: craft your design here
///
/// Ideas: a tall pill-shaped thumb with always-visible ticks, a
/// gradient progress fill, a halo / glow effect under the thumb when
/// `isDragging`, an inset / pressed-look track, or asymmetric end caps
/// (square at zero, rounded at max). Stay in `tokens.*` so the variant
/// participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomCustomSliderStyle: CustomSliderStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            let trackThickness: CGFloat = 8
            let thumbDiameter: CGFloat = configuration.isDragging ? 28 : 24

            return ZStack {
                // Inset track
                Capsule()
                    .fill(tokens.colors.textSecondary.opacity(0.18))
                    .frame(
                        width: configuration.axis == .horizontal
                            ? configuration.length : trackThickness,
                        height: configuration.axis == .horizontal
                            ? trackThickness : configuration.length
                    )

                // Tick marks
                ForEach(Array(configuration.snapOffsets.enumerated()), id: \.offset) { _, offset in
                    Circle()
                        .fill(tokens.colors.textPrimary.opacity(0.5))
                        .frame(width: 4, height: 4)
                        .offset(
                            x: configuration.axis == .horizontal
                                ? offset - configuration.length / 2 : 0,
                            y: configuration.axis == .vertical
                                ? offset - configuration.length / 2 : 0
                        )
                }

                // Thumb with accent ring
                Circle()
                    .fill(tokens.colors.accent)
                    .overlay(
                        Circle()
                            .strokeBorder(.white.opacity(0.85), lineWidth: 2)
                    )
                    .shadow(
                        color: tokens.colors.accent.opacity(configuration.isDragging ? 0.6 : 0.3),
                        radius: configuration.isDragging ? 10 : 4
                    )
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .offset(
                        x: configuration.axis == .horizontal
                            ? configuration.thumbOffset - configuration.length / 2 : 0,
                        y: configuration.axis == .vertical
                            ? configuration.thumbOffset - configuration.length / 2 : 0
                    )
                    .animation(.snappy(duration: 0.15), value: configuration.isDragging)
            }
            .frame(
                width: configuration.axis == .horizontal ? configuration.length : nil,
                height: configuration.axis == .vertical ? configuration.length : nil
            )
        }
    }

    // MARK: - Previews

    private struct _UserCustomCustomSliderPreviewHost: View {
        @State private var free: Double = 0.3
        @State private var stepped: Double = 0.5
        @State private var preset: Double = 0.5

        var body: some View {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Free drag — \(String(format: "%.2f", free))")
                        .font(.footnote)
                    CustomSlider(value: $free, in: 0...1)
                        .frame(height: 44)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Frequency snap (step 0.1) — \(String(format: "%.2f", stepped))")
                        .font(.footnote)
                    CustomSlider(
                        value: $stepped,
                        in: 0...1,
                        snap: .frequency(step: 0.1)
                    )
                    .frame(height: 44)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Preset stops — \(String(format: "%.2f", preset))")
                        .font(.footnote)
                    CustomSlider(
                        value: $preset,
                        in: 0...1,
                        snap: .fixed(positions: [0, 0.25, 0.5, 0.75, 1.0])
                    )
                    .frame(height: 44)
                }
            }
            .customSliderStyle(UserCustomCustomSliderStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomCustomSliderPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomCustomSliderPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
