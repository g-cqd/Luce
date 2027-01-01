import SwiftUI

/// Horizontal scroll-strip of capsule pills. The `0.12` selected-pill
/// fill opacity is a custom value that doesn't yet match the
/// `chipFill=0.15` / `chipMuted=0.4` stops in the opacity scale — left
/// literal pending a design pass.
struct DefaultCategoryTabBarStyle: CategoryTabBarStyle {
    @Environment(\.designTokens) private var tokens
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var selectedFillOpacity: Double {
        let base = 0.12
        return colorSchemeContrast == .increased ? base * 2.4 : base
    }

    func makeBody(configuration: Configuration) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: tokens.spacing.xxs) {
                ForEach(configuration.items) { item in
                    Button(action: item.select) {
                        HStack(spacing: tokens.spacing.xs) {
                            Image(systemName: item.systemImage)
                                .font(.caption2)
                            Text(item.title)
                                .font(.subheadline)
                        }
                        .fontWeight(item.isSelected ? .semibold : .regular)
                        .padding(.horizontal, tokens.spacing.sm)
                        .padding(.vertical, tokens.spacing.xxs)
                        .background(
                            Capsule()
                                .fill(.primary.opacity(item.isSelected ? selectedFillOpacity : 0))
                        )
                        .foregroundStyle(item.isSelected ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, tokens.spacing.l)
            .padding(.vertical, tokens.spacing.xs)
        }
    }
}

#if DEBUG
    private func _tabBarPreviewItems(selected: String) -> [CategoryTabBarStyleConfiguration.Item] {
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

    #Preview("CategoryTabBar · light") {
        PreviewSurface(.plain) {
            DefaultCategoryTabBarStyle().makeBody(
                configuration: CategoryTabBarStyleConfiguration(
                    items: _tabBarPreviewItems(selected: "Color")
                ))
        }
    }

    #Preview("CategoryTabBar · dark") {
        PreviewSurface(.plain) {
            DefaultCategoryTabBarStyle().makeBody(
                configuration: CategoryTabBarStyleConfiguration(
                    items: _tabBarPreviewItems(selected: "Color")
                ))
        }
        .preferredColorScheme(.dark)
    }
#endif
