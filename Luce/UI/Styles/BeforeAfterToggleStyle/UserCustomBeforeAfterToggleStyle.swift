import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      BeforeAfterToggle
// Path:           Luce/Features/Editor/ActionBar/BeforeAfterToggle.swift
// Style kind:     control (toolbar toggle)
// Configuration semantic fields:
//   - isShowingBefore: Bool
//   - action: () -> Void
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Before/After"
//   - value: "Showing original" / "Showing edits"
//   - hint:  context-dependent on isShowingBefore
//   - traits: default .isButton (Button)
// Tokens used in default style:
//   - .padding horizontal  → tokens.spacing.xxs
//   - .padding vertical    → tokens.spacing.xs
// Invariants not to move into styles:
//   - Tint is ambient (.foregroundStyle(.tint)); don't carry it on the
//     Configuration. The long-press gesture on ImageCanvas is an
//     alternative entry point to the same viewMode state — keep the
//     toggle visually consistent with FastPreviewToggle so toolbar
//     toggles read as a coherent set.
// Variants to author (Phase 5):
//   - .compact    # USER: smaller tap target for condensed toolbars
//   - .labeled    # USER: pill with "Before" / "After" text
//   - .mono       # USER: no active fill; foreground-only state
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [showing-before, showing-edits]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `BeforeAfterToggle` variant.
///
/// Copy the `makeBody` body from `DefaultBeforeAfterToggleStyle` as a
/// starting point, then diverge — swap the rounded-rect for a capsule,
/// try a labeled "BEFORE"/"AFTER" pill, or replace the eye glyphs with
/// `rectangle.lefthalf.inset.filled`. Pull scale values from
/// `\.designTokens` so a theme swap still propagates.
///
/// # USER: craft your design here

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomBeforeAfterToggleStyle: BeforeAfterToggleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here. Reference the semantic inputs
            // on `configuration` (isShowingBefore, action) and pull scale
            // values from `tokens` — never inline literals.
            Button(action: configuration.action) {
                Label(
                    configuration.isShowingBefore ? "Original" : "Edited",
                    systemImage: configuration.isShowingBefore ? "eye.fill" : "eye"
                )
                .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.tint)
            .padding(.horizontal, tokens.spacing.s)
            .padding(.vertical, tokens.spacing.xxs)
        }
    }

    // MARK: - Previews

    private struct _UserCustomBeforeAfterTogglePreviewHost: View {
        var body: some View {
            HStack(spacing: 16) {
                UserCustomBeforeAfterToggleStyle().makeBody(
                    configuration: BeforeAfterToggleStyleConfiguration(
                        isShowingBefore: true, action: {}
                    ))
                UserCustomBeforeAfterToggleStyle().makeBody(
                    configuration: BeforeAfterToggleStyleConfiguration(
                        isShowingBefore: false, action: {}
                    ))
            }
            .tint(.orange)
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface {
            _UserCustomBeforeAfterTogglePreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            _UserCustomBeforeAfterTogglePreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
