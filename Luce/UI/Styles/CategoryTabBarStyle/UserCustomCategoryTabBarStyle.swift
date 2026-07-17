import SwiftUI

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
