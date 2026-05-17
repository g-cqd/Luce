import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      CategoryTabBar
// Path:           Luce/Features/Editor/Adjustments/CategoryTabBar.swift
// Style kind:     behavioral (horizontal scroll of Button items)
// Configuration semantic fields:
//   - items: [Item]              (id, systemImage, title, isSelected, select)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-item from Button label (glyph + title)
//   - traits: .isButton + .isSelected when item.isSelected
//   - value: n/a
// Tokens used in default style (before/after):
//   - HStack spacing 6           → tokens.spacing.xxs
//   - inner HStack spacing 4     → tokens.spacing.xs
//   - pill .padding.h 10 / .v 6  → tokens.spacing.sm / .xxs
//   - strip .padding.h 16 / .v 4 → tokens.spacing.l / .xs
//   - 0.12 pill fill opacity     → literal (awaiting opacity.pillSelected)
// Invariants not to move into styles:
//   - Selection haptic and binding mutation are pre-wired on item.select;
//     never re-implement from the style with onTapGesture.
//   - ScrollView must allow overflow — never wrap items in a FixedLayout.
// Variants to author (Phase 5):
//   - .underline     # USER: accent underline indicator
//   - .segmented     # USER: equal-width segmented treatment
//   - .iconOnly      # USER: compact landscape mode
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [first-selected, middle-selected, last-selected, scrolled]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `CategoryTabBar` variant.
///
/// # USER: craft your design here
///
/// Ideas: an accent underline indicator instead of a filled pill, a
/// segmented-control treatment (equal-width tabs, shared container
/// background), icon-only compact mode for landscape, or a text-only
/// tab strip for a typographic theme. Stay in `tokens.*` so the
/// variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomCategoryTabBarStyle: CategoryTabBarStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: tokens.spacing.m) {
                    ForEach(configuration.items) { item in
                        Button(action: item.select) {
                            VStack(spacing: tokens.spacing.hairline) {
                                HStack(spacing: tokens.spacing.xs) {
                                    Image(systemName: item.systemImage)
                                        .font(.caption)
                                    Text(item.title)
                                        .font(.subheadline)
                                }
                                .fontWeight(item.isSelected ? .semibold : .regular)
                                .foregroundStyle(
                                    item.isSelected
                                        ? tokens.colors.accent
                                        : tokens.colors.textSecondary
                                )
                                .padding(.vertical, tokens.spacing.xxs)

                                Rectangle()
                                    .fill(item.isSelected ? tokens.colors.accent : .clear)
                                    .frame(height: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item.isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, tokens.spacing.l)
            }
        }
    }

    // MARK: - Previews

    private func _userCustomTabBarPreviewItems(
        selected: String
    ) -> [CategoryTabBarStyleConfiguration.Item] {
        let items = ["Light", "Color", "Effects", "Film", "RAW"]
        return items.map { name in
            CategoryTabBarStyleConfiguration.Item(
                id: AnyHashable(name),
                systemImage: "slider.horizontal.3",
                title: name,
                isSelected: name == selected,
                select: {}
            )
        }
    }

    private struct _UserCustomCategoryTabBarPreviewHost: View {
        var body: some View {
            UserCustomCategoryTabBarStyle().makeBody(
                configuration: CategoryTabBarStyleConfiguration(
                    items: _userCustomTabBarPreviewItems(selected: "Color")
                ))
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomCategoryTabBarPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomCategoryTabBarPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
