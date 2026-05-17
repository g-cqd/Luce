import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      MoreMenu (trigger label only — popover is system-owned)
// Path:           Luce/Features/Editor/ActionBar/MoreMenu.swift
// Style kind:     display (label for system Menu)
// Configuration semantic fields:
//   - title: String       (localized, default "More")
//   - systemImage: String (trigger glyph)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: configuration.title (carried by Label)
//   - traits: .isButton (system Menu applies)
// Tokens used in default style (before/after):
//   - (none — bare Label)
// Invariants not to move into styles:
//   - Popover contents (items, ordering, keyboard shortcuts, reset
//     confirmation) live in the shell — styles see NONE of it.
//   - Popover chrome is system-rendered; cannot be restyled.
// Variants to author (Phase 5):
//   - .glyphAccent   # USER: accent-tinted glyph only
//   - .namedDocument # USER: document title adjacent to trigger
//   - .chipFilled    # USER: accent-filled capsule trigger
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [default-glyph, custom-glyph]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `MoreMenu` trigger variant.
///
/// # USER: craft your design here
///
/// Ideas: icon-only trigger with a custom glyph (`circle.grid.2x2`,
/// `slider.horizontal.3`), accent-filled chip trigger, or a trigger
/// that surfaces the current document name alongside the menu
/// affordance. Stay in `tokens.*` so the variant participates in
/// theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomMoreMenuStyle: MoreMenuStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Image(systemName: configuration.systemImage)
                .font(.title3)
                .foregroundStyle(tokens.colors.accent)
                .accessibilityLabel(configuration.title)
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · trigger") {
        PreviewSurface(.plain) {
            HStack(spacing: 24) {
                UserCustomMoreMenuStyle().makeBody(
                    configuration: MoreMenuStyleConfiguration(
                        title: "More", systemImage: "ellipsis.circle"
                    ))
                UserCustomMoreMenuStyle().makeBody(
                    configuration: MoreMenuStyleConfiguration(
                        title: "More", systemImage: "ellipsis.circle"
                    )
                )
                .labelStyle(.iconOnly)
            }
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            HStack(spacing: 24) {
                UserCustomMoreMenuStyle().makeBody(
                    configuration: MoreMenuStyleConfiguration(
                        title: "More", systemImage: "ellipsis.circle"
                    ))
            }
        }
        .preferredColorScheme(.dark)
    }

#endif
