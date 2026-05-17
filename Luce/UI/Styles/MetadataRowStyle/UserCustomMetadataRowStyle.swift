import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      MetadataRow
// Path:           Luce/Features/Inspector/MetadataRow.swift
// Style kind:     display
// Configuration semantic fields:
//   - label: String
//   - value: String      (pre-formatted — includes units / fallbacks)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: combined children (label + value)
//   - value: n/a (already in text)
//   - traits: .staticText
// Tokens used in default style (before/after):
//   - HStack spacing 12       → tokens.spacing.m
//   - label color secondary   → tokens.colors.textSecondary
// Invariants not to move into styles:
//   - Shell pre-formats the value including unit suffixes, "Unknown"
//     fallbacks, and String(format:). Styles must not re-parse.
//   - Value uses .monospacedDigit() so numeric columns align.
// Variants to author (Phase 5):
//   - .stacked       # USER: label-over-value, left-aligned
//   - .tabular       # USER: fixed-width label column
//   - .divided       # USER: inline dividers below rows
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [short-value, long-value-wrap]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `MetadataRow` variant.
///
/// # USER: craft your design here
///
/// Ideas: a stacked layout (label above value, left-aligned) for
/// narrower screens, a tabular layout with a fixed-width label column,
/// inline dividers between rows via `.overlay(alignment: .bottom)`, or
/// uppercase tracking-wide labels (`.textCase(.uppercase)` +
/// `.kerning(0.5)`). Stay in `tokens.*` so the variant participates in
/// theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomMetadataRowStyle: MetadataRowStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(alignment: .leading, spacing: tokens.spacing.hairline) {
                Text(configuration.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(tokens.colors.textSecondary)
                    .textCase(.uppercase)
                Text(configuration.value)
                    .font(.subheadline.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Previews

    private struct _UserCustomMetadataRowPreviewHost: View {
        var body: some View {
            VStack(spacing: 12) {
                MetadataRow("Camera", value: "Apple iPhone 16 Pro")
                MetadataRow("ISO", value: "100")
                MetadataRow("Focal Length", value: "24mm")
                MetadataRow("Aperture", value: "f/1.78")
            }
            .metadataRowStyle(UserCustomMetadataRowStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.form) {
            _UserCustomMetadataRowPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.form) {
            _UserCustomMetadataRowPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
