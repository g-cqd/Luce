import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      SliderEnableToggle
// Path:           Luce/UI/Primitives/SliderEnableToggle.swift
// Style kind:     control (per-slider bypass toggle)
// Configuration semantic fields:
//   - state: State (latent | active | bypassed)
//   - action: () -> Void
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label:  depends on state ("Bypass (unavailable)" /
//             "Bypass adjustment" / "Reactivate adjustment")
//   - hint:   depends on state
//   - traits: .isSelected when active
// Tokens used in default style:
//   - font            → .caption
//   - frame           → 20 × 20 pt (literal; slider row density)
//   - foregroundStyle → .tertiary | .tint | .secondary per state
//   - opacity         → 0.4 / 1.0 / 0.9 per state
//   - animation       → easeOut 0.12s state, 0.10s press
// Invariants not to move into styles:
//   - Tint is ambient (.tint); don't carry it on Configuration.
//   - `action` is guaranteed by the shell to be a no-op when state ==
//     .latent; styles can invoke it unconditionally.
//   - Latent state must be visually distinguishable from active *and*
//     bypassed so users can tell "not yet modified" from "modified but
//     off".
// Variants to author (Phase 5):
//   - .compact    # USER: smaller glyph for very dense layouts
//   - .checkmark  # USER: checkmark.circle.fill / circle for different
//                 # visual language
//   - .mono       # USER: no tint; rely on opacity/stroke to encode
//                 # state
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [latent, active, bypassed]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `SliderEnableToggle` variant.
///
/// Copy `makeBody` from `DefaultSliderEnableToggleStyle` as a starting
/// point, then diverge — swap circles for a tiny power glyph, try a
/// chip with the parameter's abbreviated name, or drop tint entirely
/// in favor of stroke weight. Pull scale values from `\.designTokens`
/// so a theme swap still propagates.
///
/// # USER: craft your design here

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomSliderEnableToggleStyle: SliderEnableToggleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here. Reference `configuration.state`
            // and pull dimension / color values from `tokens` — never
            // inline literals.
            Button(action: configuration.action) {
                Image(systemName: symbolName(for: configuration.state))
                    .font(.caption)
            }
            .foregroundStyle(.tint)
            .opacity(configuration.state == .latent ? 0.4 : 1.0)
        }

        private func symbolName(for state: Configuration.State) -> String {
            switch state {
                case .latent: "power"
                case .active: "checkmark"
                case .bypassed: "slash.circle"
            }
        }
    }

    // MARK: - Previews

    private struct _UserCustomSliderEnableTogglePreviewHost: View {
        var body: some View {
            HStack(spacing: 24) {
                UserCustomSliderEnableToggleStyle().makeBody(
                    configuration: SliderEnableToggleStyleConfiguration(
                        state: .latent, action: {}
                    ))
                UserCustomSliderEnableToggleStyle().makeBody(
                    configuration: SliderEnableToggleStyleConfiguration(
                        state: .active, action: {}
                    ))
                UserCustomSliderEnableToggleStyle().makeBody(
                    configuration: SliderEnableToggleStyleConfiguration(
                        state: .bypassed, action: {}
                    ))
            }
            .tint(.orange)
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface {
            _UserCustomSliderEnableTogglePreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            _UserCustomSliderEnableTogglePreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
