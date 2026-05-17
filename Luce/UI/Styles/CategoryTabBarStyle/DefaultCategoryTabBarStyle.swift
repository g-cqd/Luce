import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor
/// `CategoryTabBar` chrome.
///
/// | Original literal                   | Token path              | Value |
/// |------------------------------------|-------------------------|-------|
/// | `HStack(spacing: 6)`               | `tokens.spacing.xxs`    | 6     |
/// | inner `HStack(spacing: 4)`         | `tokens.spacing.xs`     | 4     |
/// | `.padding(.horizontal, 10)` (pill) | `tokens.spacing.sm`     | 10    |
/// | `.padding(.vertical, 6)` (pill)    | `tokens.spacing.xxs`    | 6     |
/// | `.padding(.horizontal)` (strip)    | `tokens.spacing.l`      | 16    |
/// | `.padding(.vertical, 4)` (strip)   | `tokens.spacing.xs`     | 4     |
///
/// The `0.12` selected-pill fill opacity is a custom value not in the
/// opacity scale (which currently covers `chipFill=0.15` and
/// `chipMuted=0.4`). Left literal to match the Phase-0 pixel baseline;
/// normalizing is a future design-pass job.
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
