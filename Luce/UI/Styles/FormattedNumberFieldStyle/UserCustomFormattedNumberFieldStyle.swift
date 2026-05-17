import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      FormattedNumberField
// Path:           Luce/UI/Primitives/FormattedNumberField.swift
// Style kind:     display (wraps shell-composed TextField body)
// Configuration semantic fields:
//   - accessibilityLabel: String
//   - fractionDigits: Int
//   - width: CGFloat        (Dynamic-Type-scaled by caller)
//   - isFocused: Bool       (live @FocusState readback)
//   - body: AnyView         (pre-composed TextField — do not rebuild)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: configuration.accessibilityLabel (applied on TextField)
//   - value: read from bound Double by system
//   - traits: .isKeyboardKey / text input — already on body
// Tokens used in default style (before/after):
//   - .padding horizontal 6 → tokens.spacing.xxs
//   - cornerRadius 5        → tokens.radius.field
//   - 0.05 / 0.1 fill       → literal (awaiting opacity.fieldIdle/Focused)
// Invariants not to move into styles:
//   - Draft state, focus wiring, submit/commit path live on the shell.
//   - Style must render `configuration.body` verbatim, never re-create
//     a TextField or re-bind.
// Variants to author (Phase 5):
//   - .underline     # USER: borderless single-line underline
//   - .accented      # USER: prominent modified state
//   - .tabular       # USER: RAW / export grid alignment
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [idle, focused]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `FormattedNumberField` variant.
///
/// # USER: craft your design here
///
/// Ideas: a borderless underline-only treatment, a segmented-control
/// adjacent for unit switching, a prominent accent when modified, or
/// a tabular-numeric alignment treatment for RAW / export grids. Stay
/// in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomFormattedNumberFieldStyle: FormattedNumberFieldStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            configuration.body
                .font(.caption.monospacedDigit())
                .foregroundStyle(tokens.colors.textPrimary)
                .multilineTextAlignment(.trailing)
                .frame(width: configuration.width)
                .padding(.horizontal, tokens.spacing.s)
                .padding(.vertical, tokens.spacing.hairline)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(
                            configuration.isFocused ? tokens.colors.accent : tokens.colors.textSecondary
                        )
                        .frame(height: 1)
                }
        }
    }

    // MARK: - Previews

    private struct _UserCustomFormattedNumberFieldPreviewHost: View {
        @State var value: Double = 42.5
        var body: some View {
            FormattedNumberField(accessibilityLabel: "Exposure", value: $value, fractionDigits: 2)
                .formattedNumberFieldStyle(UserCustomFormattedNumberFieldStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomFormattedNumberFieldPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomFormattedNumberFieldPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
