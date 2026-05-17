import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      MetadataSection
// Path:           Luce/Features/Inspector/PhotoMetadataList.swift
// Style kind:     container (slot-composed)
// Configuration semantic fields:
//   - title: String
//   - content: AnyView     (caller-supplied VStack of MetadataRows)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-row (section header is decorative)
//   - traits: children are .staticText
// Tokens used in default style (before/after):
//   - VStack spacing 12      → tokens.spacing.m
// Invariants not to move into styles:
//   - Styles may decorate header and outer container, but must render
//     configuration.content verbatim — no reordering, no iteration.
// Variants to author (Phase 5):
//   - .allCaps        # USER: tracking-wide uppercase header
//   - .disclosure     # USER: collapsible
//   - .card           # USER: elevated surface backdrop
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [single-row, multi-row]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `MetadataSection` variant.
///
/// # USER: craft your design here
///
/// Ideas: an all-caps tracking-wide header (`.textCase(.uppercase)` +
/// `.kerning(0.5)`) on a secondary-tinted color, a disclosure-group
/// header that collapses the section, a leading vertical accent bar
/// using `tokens.colors.accent`, or a card-style section with
/// `tokens.colors.surfaceElevated` background + `tokens.radius.m`
/// corners. Stay in `tokens.*` so the variant participates in theme
/// swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomMetadataSectionStyle: MetadataSectionStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(alignment: .leading, spacing: tokens.spacing.s) {
                Text(configuration.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tokens.colors.textSecondary)
                    .textCase(.uppercase)
                    .kerning(0.5)
                configuration.content
            }
            .padding(tokens.spacing.m)
            .background(
                tokens.colors.surfaceElevated,
                in: RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous))
        }
    }

    // MARK: - Previews

    private struct _UserCustomMetadataSectionPreviewHost: View {
        var body: some View {
            MetadataSection("Capture") {
                VStack(spacing: 12) {
                    MetadataRow("Camera", value: "Apple iPhone 16 Pro")
                    MetadataRow("ISO", value: "100")
                    MetadataRow("Focal Length", value: "24mm")
                }
            }
            .metadataSectionStyle(UserCustomMetadataSectionStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.form) {
            _UserCustomMetadataSectionPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.form) {
            _UserCustomMetadataSectionPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
