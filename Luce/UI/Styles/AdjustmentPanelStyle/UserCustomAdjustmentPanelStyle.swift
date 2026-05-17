import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      AdjustmentPanel
// Path:           Luce/Features/Editor/Adjustments/AdjustmentPanel.swift
// Style kind:     container (slot-composed: tabBar + section)
// Configuration semantic fields:
//   - tabBar: AnyView   (CategoryTabBar bound to selection state)
//   - section: AnyView  (selected *Section decorated with .id + .transition)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-child (tabBar items + section rows)
// Tokens used in default style (before/after):
//   - VStack spacing 0         → literal (load-bearing: tab-bar flush)
//   - section .padding.h 16    → tokens.spacing.l
//   - section .padding.top 12  → tokens.spacing.m
//   - section .padding.bot 20  → literal (awaiting token between l and xl)
// Invariants not to move into styles:
//   - VStack spacing 0 is load-bearing — tab-bar and section share no gap.
//   - `.id(selection)` + `.transition(.opacity)` on section are shell-
//     owned for cross-fade; do not strip.
//   - Tab selection + capability-driven visibility = shell-owned state.
// Variants to author (Phase 5):
//   - .stickyHairline  # USER: sticky tab bar + bottom stroke
//   - .sidebar         # USER: leading tab bar, inline section
//   - .floatingPill    # USER: elevated "pill" tab bar
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [Light, Color, RAW] (per section selection)
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `AdjustmentPanel` variant.
///
/// # USER: craft your design here
///
/// Ideas: a sticky tab bar with a hairline bottom stroke, a sidebar
/// variant that puts the tab bar on the leading edge instead of on
/// top, or a floating "pill" tab bar with surface elevation. Stay in
/// `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomAdjustmentPanelStyle: AdjustmentPanelStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(spacing: 0) {
                configuration.tabBar
                    .background(tokens.colors.surface)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(tokens.colors.textSecondary.opacity(0.12))
                            .frame(height: 1)
                    }

                configuration.section
                    .padding(.horizontal, tokens.spacing.l)
                    .padding(.vertical, tokens.spacing.m)
            }
        }
    }

    // MARK: - Previews

    private func _userCustomAdjustmentPanelPreviewTabs(
        selected: String
    ) -> [CategoryTabBarStyleConfiguration.Item] {
        ["Light", "Color", "Effects", "Film", "RAW"].map { name in
            CategoryTabBarStyleConfiguration.Item(
                id: AnyHashable(name),
                systemImage: "slider.horizontal.3",
                title: name,
                isSelected: name == selected,
                select: {}
            )
        }
    }

    private struct _UserCustomAdjustmentPanelPreviewHost: View {
        var body: some View {
            UserCustomAdjustmentPanelStyle().makeBody(
                configuration: AdjustmentPanelStyleConfiguration(
                    tabBar: AnyView(
                        DefaultCategoryTabBarStyle().makeBody(
                            configuration: CategoryTabBarStyleConfiguration(
                                items: _userCustomAdjustmentPanelPreviewTabs(selected: "Light")
                            ))
                    ),
                    section: AnyView(
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Exposure").font(.subheadline)
                            Text("Contrast").font(.subheadline)
                            Text("Highlights").font(.subheadline)
                        }
                    )
                ))
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain, padding: 0) {
            _UserCustomAdjustmentPanelPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain, padding: 0) {
            _UserCustomAdjustmentPanelPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
