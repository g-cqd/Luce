import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      SideDrawerContainer
// Path:           Luce/Features/Editor/Drawer/SideDrawerContainer.swift
// Style kind:     container (chrome only — shell owns physics)
// Configuration semantic fields:
//   - canvas / actionBar / panel / librarySection / dragHandle: AnyView
//   - isReduceMotion: Bool
//   - safeBottomInset: CGFloat
//   - visibleWidth / hiddenAmount / layoutWidth: CGFloat
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-slot children; dragHandle is the resize affordance
// Tokens used in default style (before/after):
//   - leading corner radius 24    → tokens.radius.l
//   - outer inset 8 (v / trailing) → tokens.spacing.s
//   - library .padding.h 8         → tokens.spacing.s
//   - library .padding.top 6       → tokens.spacing.xxs
//   - panel bottom max(inset, 16)  → tokens.spacing.l floor
//   - Divider .opacity(0.3)        → literal (Tier-1 token cleanup)
// Invariants not to move into styles:
//   - visibleWidth / hiddenAmount / layoutWidth are physics output —
//     never mutate; drawer stays at layoutWidth so the .glassEffect
//     shape doesn't recomposite during drag.
//   - No isMinimumDetent swap — side drawer has no compact bar.
//   - Drag physics + library-open auto-expand = shell-owned.
// Variants to author (Phase 5):
//   - .tintedGlass  # USER: surfaceElevated + stroke instead of .glassEffect
//   - .flush        # USER: no inset, full-bleed trailing panel
//   - .topHandle    # USER: handle along top edge
//   - .boldDivider  # USER: textSecondary divider
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [closed, half-open, full-open, library-open]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `SideDrawerContainer` variant.
///
/// # USER: craft your design here
///
/// Ideas: a tinted glass drawer (swap `.glassEffect(in:)` for a
/// `tokens.colors.surfaceElevated.opacity(...)` fill + subtle stroke), a
/// borderless flush panel (skip the outer inset + leading-corner rounding
/// for a full-bleed trailing panel), a handle relocated to the top edge,
/// or a divider promoted to `tokens.colors.textSecondary`. Stay in
/// `tokens.*` so the variant participates in theme swaps and never touch
/// `configuration.visibleWidth` / `.hiddenAmount` / `.layoutWidth` —
/// those are the shell's physics output and mutating them desyncs the
/// canvas reservation from the drawer position.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomSideDrawerContainerStyle: SideDrawerContainerStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            let sideShape = UnevenRoundedRectangle(
                topLeadingRadius: tokens.radius.l,
                bottomLeadingRadius: tokens.radius.l,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )

            HStack(spacing: 0) {
                configuration.canvas
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Color.clear
                    .frame(width: configuration.visibleWidth)
            }
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                    configuration.dragHandle

                    VStack(spacing: 0) {
                        configuration.actionBar
                        Divider()
                            .overlay(tokens.colors.textSecondary.opacity(tokens.opacity.chipMuted))
                        configuration.librarySection
                            .padding(.horizontal, tokens.spacing.s)
                            .padding(.top, tokens.spacing.xxs)
                        configuration.panel
                            .padding(.bottom, max(configuration.safeBottomInset, tokens.spacing.l))
                            .clipShape(Rectangle())
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: configuration.layoutWidth)
                .frame(maxHeight: .infinity)
                .background(tokens.colors.surfaceElevated, in: sideShape)
                .clipShape(sideShape)
                .padding(.vertical, tokens.spacing.s)
                .padding(.trailing, tokens.spacing.s)
                .offset(x: configuration.hiddenAmount)
            }
            .ignoresSafeArea(.container, edges: .trailing)
        }
    }

// No preview: container styles host their content from `EditorScreen` and have
// no useful standalone preview. See `Luce/Features/Editor/EditorScreen.swift`.

#endif
