import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      PresetRow
// Path:           Luce/Features/Presets/PresetsScreen.swift
// Style kind:     behavioral (button label slot)
// Configuration semantic fields:
//   - name: String
//   - action: () -> Void    (applies preset & dismisses sheet)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: action's accessibility comes from Button label (name)
//   - traits: .isButton
// Tokens used in default style (before/after):
//   - VStack spacing 4        → tokens.spacing.xs
//   - caption foreground      → tokens.colors.textSecondary
// Invariants not to move into styles:
//   - The style must render a Button bound to configuration.action —
//     tap handling / sheet dismissal is shell-owned behavior.
// Variants to author (Phase 5):
//   - .chevron       # USER: trailing chevron affordance
//   - .glyph         # USER: leading initials chip
//   - .single        # USER: drop the subtitle caption
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [resting]  (pressed state tracked by underlying Button)
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `PresetRow` variant.
///
/// # USER: craft your design here
///
/// Ideas: a trailing chevron affordance (`Image(systemName: "chevron.right")`
/// tinted `tokens.colors.textSecondary`), a leading preset-glyph chip
/// (tinted capsule with the preset's initials), a cleaner single-line
/// variant that drops the subtitle, or a stamped "Apply" button trailing
/// the name. Stay in `tokens.*` so the variant participates in theme
/// swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomPresetRowStyle: PresetRowStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Button(action: configuration.action) {
                HStack(spacing: tokens.spacing.m) {
                    VStack(alignment: .leading, spacing: tokens.spacing.hairline) {
                        Text(configuration.name)
                            .font(.body.weight(.medium))
                        Text("Apply compatible edits")
                            .font(.caption)
                            .foregroundStyle(tokens.colors.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .foregroundStyle(tokens.colors.textSecondary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · light") {
        PreviewSurface(.form) {
            VStack(alignment: .leading, spacing: 12) {
                UserCustomPresetRowStyle().makeBody(
                    configuration: PresetRowStyleConfiguration(
                        name: "Warm Film", action: {}
                    ))
                Divider()
                UserCustomPresetRowStyle().makeBody(
                    configuration: PresetRowStyleConfiguration(
                        name: "Cold Morning", action: {}
                    ))
            }
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.form) {
            VStack(alignment: .leading, spacing: 12) {
                UserCustomPresetRowStyle().makeBody(
                    configuration: PresetRowStyleConfiguration(
                        name: "Warm Film", action: {}
                    ))
            }
        }
        .preferredColorScheme(.dark)
    }

#endif
