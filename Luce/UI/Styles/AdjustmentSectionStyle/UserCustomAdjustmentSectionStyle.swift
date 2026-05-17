import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      AdjustmentSection (shared: Color/Light/Optics/Effects/Film/RAW)
// Path:           Luce/Features/Editor/Adjustments/*Section.swift
// Style kind:     container (slot-composed)
// Configuration semantic fields:
//   - content: AnyView   (rows: ValueSlider / Toggle / conditional)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-row (section container is structural)
// Tokens used in default style (before/after):
//   - VStack spacing 10        → tokens.spacing.sm
// Invariants not to move into styles:
//   - Row ordering and content belong to the enclosing *Section shell;
//     styles must render configuration.content verbatim.
// Variants to author (Phase 5):
//   - .card          # USER: grouped list card with surface backdrop
//   - .divided       # USER: hairline dividers between rows
//   - .dense         # USER: tighter "tape" layout
//   - .accentedEdge  # USER: leading accent stripe
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [few-rows, many-rows, with-toggle]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored adjustment-section variant.
///
/// # USER: craft your design here
///
/// Ideas: a card / grouped-list treatment with a subtle surface
/// background + rounded corners, a hairline divider between rows,
/// tighter spacing for a dense "tape" layout, or an accent strip on
/// the leading edge. Stay in `tokens.*` so the variant participates
/// in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomAdjustmentSectionStyle: AdjustmentSectionStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(alignment: .leading, spacing: tokens.spacing.m) {
                configuration.content
            }
            .padding(tokens.spacing.m)
            .background(tokens.colors.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous))
        }
    }

    // MARK: - Previews

    private struct _UserCustomAdjustmentSectionPreviewHost: View {
        var body: some View {
            UserCustomAdjustmentSectionStyle().makeBody(
                configuration: AdjustmentSectionStyleConfiguration(
                    content: AnyView(
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Exposure").font(.subheadline)
                            Text("Contrast").font(.subheadline)
                            Text("Highlights").font(.subheadline)
                            Toggle("Auto Tone", isOn: .constant(true))
                        }
                    )
                ))
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain, padding: 16) {
            _UserCustomAdjustmentSectionPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain, padding: 16) {
            _UserCustomAdjustmentSectionPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
