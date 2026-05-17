import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      BottomDrawerContainer
// Path:           Luce/Features/Editor/Drawer/BottomDrawerContainer.swift
// Style kind:     container (chrome only — shell owns physics)
// Configuration semantic fields:
//   - canvas / actionBar / compactBar / panel / librarySection / dragHandle: AnyView
//   - isMinimumDetent: Bool         (drives compactBar ↔ actionBar+panel swap)
//   - isReduceMotion: Bool
//   - visibleHeight / hiddenAmount / layoutHeight / bottomPadding / displayCornerRadius: CGFloat
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-slot children
//   - traits: .updatesFrequently on canvas; dragHandle is the affordance
// Tokens used in default style (before/after):
//   - canvas .padding.bottom 4    → tokens.spacing.xs
//   - library .padding.h 12       → tokens.spacing.m
//   - compactBar .padding.v 4     → tokens.spacing.xs
//   - Color.black backdrop, Divider .opacity(0.3), image corner
//     radius 0.22 × display (6…14) → literals (Tier-1 token cleanup)
// Invariants not to move into styles:
//   - visibleHeight / hiddenAmount / layoutHeight are physics output —
//     mutating them desyncs canvas reservation from drawer position.
//   - The drawer subtree MUST be laid out once at layoutHeight and
//     translated via .offset(y:) so the ~15-slider subtree doesn't
//     relayout during 120 Hz drag.
//   - Detent array + rubber-band math + snap haptic = shell-owned.
// Variants to author (Phase 5):
//   - .glass        # USER: glass-backed drawer tint
//   - .radiusHard   # USER: hardwired tokens.radius.m canvas corners
//   - .boldDivider  # USER: textSecondary divider instead of 0.3 opacity
//   - .smoothCross  # USER: .smooth animation instead of .easeInOut
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [minimum-detent, expanded, library-open × expanded]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `BottomDrawerContainer` variant.
///
/// # USER: craft your design here
///
/// Ideas: a glass-backed drawer that tints the black backdrop to a dark
/// translucent surface (pair with `.glassEffect(in: ...)` on the overlay),
/// a larger image gap using `tokens.spacing.s`, a more aggressive image
/// corner radius (skip the `0.22`-of-display-corner heuristic and hardwire
/// `tokens.radius.m`), a bolder divider using `tokens.colors.textSecondary`
/// instead of `.opacity(0.3)`, or swapping the `.easeInOut` crossfade for
/// `.smooth`. Stay in `tokens.*` so the variant participates in theme swaps
/// and never touch `configuration.visibleHeight` / `.hiddenAmount` /
/// `.layoutHeight` — those are the shell's physics output and mutating
/// them desyncs the canvas reservation from the drawer position.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomBottomDrawerContainerStyle: BottomDrawerContainerStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(spacing: 0) {
                configuration.canvas
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: tokens.radius.m,
                            bottomTrailingRadius: tokens.radius.m,
                            topTrailingRadius: 0,
                            style: .continuous
                        )
                    )
                    .padding(.bottom, tokens.spacing.s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Color.clear
                    .frame(height: configuration.visibleHeight + configuration.bottomPadding)
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    configuration.dragHandle
                    configuration.librarySection
                        .padding(.horizontal, tokens.spacing.m)

                    Group {
                        if configuration.isMinimumDetent {
                            configuration.compactBar
                                .padding(.vertical, tokens.spacing.xs)
                        } else {
                            VStack(spacing: 0) {
                                configuration.actionBar
                                Divider()
                                    .overlay(
                                        tokens.colors.textSecondary.opacity(tokens.opacity.chipMuted))
                                configuration.panel
                                    .clipShape(Rectangle())
                                    .frame(maxHeight: .infinity)
                            }
                        }
                    }
                    .animation(
                        configuration.isReduceMotion ? nil : .smooth,
                        value: configuration.isMinimumDetent
                    )
                }
                .frame(height: configuration.layoutHeight, alignment: .top)
                .frame(maxWidth: .infinity)
                .padding(.bottom, configuration.bottomPadding)
                .background(tokens.colors.surfaceElevated)
                .offset(y: configuration.hiddenAmount)
            }
            .background(tokens.colors.surface)
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

// No preview: container styles host their content from `EditorScreen` and have
// no useful standalone preview. See `Luce/Features/Editor/EditorScreen.swift`.

#endif
