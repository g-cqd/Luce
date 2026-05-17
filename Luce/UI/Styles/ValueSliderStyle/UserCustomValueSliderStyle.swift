import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ValueSlider (generic over BinaryFloatingPoint)
// Path:           Luce/UI/Primitives/ValueSlider.swift
// Style kind:     behavioral (slot-composed)
// Configuration semantic fields:
//   - title: String
//   - isModified: Bool          (value ≠ baseline by epsilon)
//   - titleLabel: AnyView       (Text + reset gesture attached)
//   - field: AnyView            (FormattedNumberField pre-wired)
//   - slider: AnyView           (native Slider + baseline-cross haptics)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: title (applied on native Slider via system)
//   - value: formatted value string ("%.2f")
//   - traits: .adjustable (native Slider)
// Tokens used in default style (before/after):
//   - VStack spacing 6        → tokens.spacing.xxs
//   - HStack spacing 8        → tokens.spacing.s
//   - Spacer minLength 4      → tokens.spacing.xs
//   - .tint(.accentColor)     → tokens.colors.accent
// Invariants not to move into styles:
//   - Double-tap-to-reset is baked into titleLabel; styles must not
//     rebuild or replace it.
//   - Baseline-cross haptics live on slider's onEditingChanged; styles
//     must render the AnyView verbatim.
//   - Clamping / snapping / @FocusState all shell-owned.
// Variants to author (Phase 5):
//   - .compact       # USER: single-row title/slider/field
//   - .accented      # USER: prominent modified container
//   - .ticked        # USER: tick underlay on track
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [at-baseline, modified]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ValueSlider` variant.
///
/// # USER: craft your design here
///
/// Ideas: a horizontal compact row (title left, slider middle, field
/// right — single baseline), an accented container when `isModified`,
/// a tick-mark underlay on the track, or a tabular-numeric value badge
/// above the thumb. Stay in `tokens.*` so the variant participates in
/// theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomValueSliderStyle: ValueSliderStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.s) {
                    configuration.titleLabel
                        .font(.footnote.weight(configuration.isModified ? .semibold : .regular))
                        .foregroundStyle(
                            configuration.isModified
                                ? tokens.colors.accent
                                : tokens.colors.textPrimary
                        )

                    Spacer(minLength: tokens.spacing.xs)

                    configuration.field
                }

                configuration.slider
                    .tint(
                        configuration.isModified
                            ? tokens.colors.accent
                            : tokens.colors.textSecondary
                    )
            }
        }
    }

    // MARK: - Previews

    /// Hosts a real `ValueSlider` with state so the slider, field, and.
    ///
    /// double-tap-to-reset gesture all live-update inside the Xcode preview.
    /// Two instances are rendered side-by-side: one at baseline (`isModified
    /// == false`) and one offset (`isModified == true`) so both branches of
    /// the style's chrome are visible at a glance.
    private struct _UserCustomValueSliderPreviewHost: View {
        @State private var atBaseline: Double = 0.0
        @State private var modified: Double = 0.4

        var body: some View {
            VStack(alignment: .leading, spacing: 24) {
                ValueSlider(
                    title: "Temperature (baseline)",
                    value: $atBaseline,
                    range: -1.0...1.0,
                    baseline: 0.0
                )
                ValueSlider(
                    title: "Temperature (modified)",
                    value: $modified,
                    range: -1.0...1.0,
                    baseline: 0.0
                )
            }
            .valueSliderStyle(UserCustomValueSliderStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomValueSliderPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomValueSliderPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
