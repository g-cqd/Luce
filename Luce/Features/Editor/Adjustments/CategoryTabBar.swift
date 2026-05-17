import SwiftUI

/// Horizontal pill strip that selects the active adjustment category.
///
/// Tap triggers a light haptic impact. Selection state is owned by
/// the caller; visual chrome is delegated to the ambient
/// `CategoryTabBarStyle`.
struct CategoryTabBar: View {
    let categories: [AdjustmentCategory]
    @Binding var selection: AdjustmentCategory

    @Environment(\.categoryTabBarStyle) private var style
    @Environment(\.haptics) private var haptics

    var body: some View {
        let items = categories.map { category in
            CategoryTabBarStyleConfiguration.Item(
                id: AnyHashable(category.id),
                systemImage: category.icon,
                title: category.title,
                isSelected: selection == category,
                select: {
                    selection = category
                    haptics.lightImpact()
                }
            )
        }
        let configuration = CategoryTabBarStyleConfiguration(items: items)
        return AnyView(style.makeBody(configuration: configuration))
    }
}
