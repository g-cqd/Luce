import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      FastPreviewToggle
// Path:           Luce/Features/Editor/FastPreview/FastPreviewToggle.swift
// Style kind:     behavioral (button with nested ButtonStyle for press)
// Configuration semantic fields:
//   - isActive: Bool
//   - action: () -> Void  (shell wires to EditorPresenter.toggleFastPreview)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Fast Preview"
//   - value: "On" | "Off" (driven by isActive)
//   - hint: Tap to decode RAW / switch back to embedded preview
//   - traits: .isButton (native Button)
// Tokens used in default style (before/after):
//   - 6pt inset horizontal → tokens.spacing.xxs
//   - 4pt inset vertical   → tokens.spacing.xs
//   - 28pt tap target / cornerRadius 8 / 0.22/0.32 tint / 0.12s animation
//     → literal (Tier-1 token cleanup later)
// Invariants not to move into styles:
//   - Press-feedback (isPressed) lives on a nested ButtonStyle — the
//     outer style cannot read GestureState here; don't try.
//   - Tap action is wired via Button; don't intercept with onTapGesture.
// Variants to author (Phase 5):
//   - .labeledPill   # USER: "Fast" / "RAW" capsule label
//   - .bordered      # USER: bordered inline control
//   - .dot           # USER: small corner indicator
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [active × {resting, pressed}, inactive × {resting, pressed}]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `FastPreviewToggle` variant.
///
/// # USER: craft your design here
///
/// Ideas: a labeled pill (`sparkles` + "Fast" text) that swaps to
/// "RAW" when active, a bordered toggle that lives inline with other
/// labeled controls, a SwiftUI `Toggle` with a custom glyph, or a
/// compact dot indicator that hugs the corner of another button. Stay
/// in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomFastPreviewToggleStyle: FastPreviewToggleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Button(action: configuration.action) {
                HStack(spacing: tokens.spacing.xs) {
                    Image(systemName: "sparkles")
                    Text(configuration.isActive ? "Fast" : "RAW")
                        .font(.footnote.weight(.semibold))
                }
                .padding(.horizontal, tokens.spacing.sm)
                .padding(.vertical, tokens.spacing.xxs)
                .background(
                    Capsule().fill(
                        configuration.isActive
                            ? tokens.colors.accent.opacity(tokens.opacity.chipFill)
                            : Color.clear
                    )
                )
                .foregroundStyle(
                    configuration.isActive
                        ? AnyShapeStyle(tokens.colors.accent)
                        : AnyShapeStyle(tokens.colors.textSecondary)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fast Preview")
            .accessibilityValue(configuration.isActive ? "On" : "Off")
        }
    }

    // MARK: - Previews

    private struct _UserCustomFastPreviewTogglePreviewHost: View {
        var body: some View {
            HStack(spacing: 16) {
                UserCustomFastPreviewToggleStyle().makeBody(
                    configuration: FastPreviewToggleStyleConfiguration(
                        isActive: true, action: {}
                    ))
                UserCustomFastPreviewToggleStyle().makeBody(
                    configuration: FastPreviewToggleStyleConfiguration(
                        isActive: false, action: {}
                    ))
            }
            .tint(.orange)
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface {
            _UserCustomFastPreviewTogglePreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            _UserCustomFastPreviewTogglePreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
