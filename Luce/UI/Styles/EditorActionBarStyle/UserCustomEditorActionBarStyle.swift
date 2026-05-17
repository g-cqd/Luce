import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      EditorActionBar
// Path:           Luce/Features/Editor/ActionBar/EditorActionBar.swift
// Style kind:     container (leading + trailing AnyView slots)
// Configuration semantic fields:
//   - isCompact: Bool            (horizontal size class)
//   - hasImage: Bool             (document loaded)
//   - leading: AnyView           (import + history, capability-gated)
//   - trailing: AnyView          (discovery, fast preview, export, more, …)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-button in slots (shell attaches)
//   - traits: .isButton (native buttons)
// Tokens used in default style (before/after):
//   - compact group spacing 12     → tokens.spacing.m
//   - regular group spacing 16     → tokens.spacing.l
//   - .padding.h 16                → tokens.spacing.l
//   - .padding.v 6                 → tokens.spacing.xxs
// Invariants not to move into styles:
//   - Capability guards (hasImage, hasRAWData, isRegular) already drive
//     slot composition in the shell. Styles must not re-evaluate.
//   - Cmd-O hidden shortcut lives in the leading slot; don't re-bind.
// Variants to author (Phase 5):
//   - .pill          # USER: capsule bar on surfaceElevated
//   - .bordered      # USER: .buttonStyle(.bordered) treatment
//   - .twoRow        # USER: stacked rows on regular size class
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [compact + hasImage, regular + hasImage, compact + no image]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `EditorActionBar` variant.
///
/// # USER: craft your design here
///
/// Ideas: a pill-shaped bar that hugs `tokens.colors.surfaceElevated`,
/// bordered buttons (`.buttonStyle(.bordered)`), larger touch targets
/// via `.font(.title2)` + `tokens.spacing.s` vertical padding, or a
/// two-row layout when `!configuration.isCompact` that stacks history
/// above the trailing group. Stay in `tokens.*` so the variant
/// participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomEditorActionBarStyle: EditorActionBarStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            HStack(spacing: tokens.spacing.m) {
                configuration.leading
                Spacer()
                configuration.trailing
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .font(.body)
            .padding(.horizontal, tokens.spacing.l)
            .padding(.vertical, tokens.spacing.s)
            .background(tokens.colors.surfaceElevated)
        }
    }

    // MARK: - Previews

    private struct _UserCustomEditorActionBarPreviewHost: View {
        let isCompact: Bool
        var body: some View {
            UserCustomEditorActionBarStyle().makeBody(
                configuration: EditorActionBarStyleConfiguration(
                    isCompact: isCompact,
                    hasImage: true,
                    leading: AnyView(
                        HStack {
                            Button {
                            } label: {
                                Image(systemName: "photo.badge.plus")
                            }
                            Button {
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                            Button {
                            } label: {
                                Image(systemName: "arrow.uturn.forward")
                            }
                        }
                    ),
                    trailing: AnyView(
                        HStack {
                            Button {
                            } label: {
                                Image(systemName: "sparkles")
                            }
                            Button {
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                            }
                            Button {
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                    )
                ))
        }
    }

    #Preview("UserCustom · compact") {
        PreviewSurface(.plain, padding: 0) {
            _UserCustomEditorActionBarPreviewHost(isCompact: true)
        }
        .preferredColorScheme(.dark)
    }

    #Preview("UserCustom · regular") {
        PreviewSurface(.plain, padding: 0) {
            _UserCustomEditorActionBarPreviewHost(isCompact: false)
        }
        .preferredColorScheme(.dark)
    }

#endif
