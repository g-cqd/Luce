import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      DrawerHandle
// Path:           Luce/UI/Primitives/DrawerHandle.swift
// Style kind:     display
// Configuration semantic fields:
//   - orientation: DrawerHandle.Orientation  (horizontal | vertical)
//   - hitAreaExtent: CGFloat                  (drag-axis min, HIG 44pt)
//   - opacity: Double                         (per-call-site visibility)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: shell-provided ("Drawer handle")
//   - value: n/a
//   - traits: .isButton / drag gesture lives on the enclosing drawer
// Tokens used in default style (before/after):
//   - .padding perpendicular 6 → tokens.spacing.xxs
//   - capsule 38 × 5           → @ScaledMetric (no token — paired unit)
// Invariants not to move into styles:
//   - hitAreaExtent MUST be honored so the enclosing drawer's drag
//     gesture can reach 44pt. No gesture attachment inside the style.
// Variants to author (Phase 5):
//   - .rails       # USER: two-tick grab rails
//   - .glass       # USER: Liquid-Glass material backdrop
//   - .sharp       # USER: rectangle not capsule
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [horizontal × {low-opacity, high-opacity}, vertical]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `DrawerHandle` variant.
///
/// # USER: craft your design here
///
/// Ideas worth trying: a sharper rectangle (not a capsule), a
/// two-tone fill, a subtle gradient, a material-backed affordance
/// that mirrors Liquid Glass, or a dual-tick "grab rails" look. Keep
/// the `hitAreaExtent` honored — it's the only thing the drawer's
/// drag gesture uses to reach HIG's 44pt target.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomDrawerHandleStyle: DrawerHandleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            let isHorizontal = configuration.orientation == .horizontal
            return RoundedRectangle(cornerRadius: tokens.radius.xs, style: .continuous)
                .fill(.tint.opacity(configuration.opacity))
                .frame(
                    width: isHorizontal ? 48 : 4,
                    height: isHorizontal ? 4 : 48
                )
                .frame(
                    maxWidth: isHorizontal ? .infinity : nil,
                    maxHeight: isHorizontal ? nil : .infinity
                )
                .padding(isHorizontal ? .vertical : .horizontal, tokens.spacing.xxs)
                .frame(
                    minWidth: isHorizontal ? nil : configuration.hitAreaExtent,
                    minHeight: isHorizontal ? configuration.hitAreaExtent : nil
                )
                .contentShape(Rectangle())
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · horizontal") {
        PreviewSurface {
            DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.35)
                .frame(height: 44)
                .drawerHandleStyle(UserCustomDrawerHandleStyle())
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.5)
                .frame(height: 44)
                .drawerHandleStyle(UserCustomDrawerHandleStyle())
        }
        .preferredColorScheme(.dark)
    }

#endif
