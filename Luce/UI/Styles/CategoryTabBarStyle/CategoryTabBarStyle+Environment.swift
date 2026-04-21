import SwiftUI

extension EnvironmentValues {
    @Entry var categoryTabBarStyle: any CategoryTabBarStyle =
        DefaultCategoryTabBarStyle()
}

extension View {
    /// Apply a `CategoryTabBarStyle` to every `CategoryTabBar` in
    /// this subtree.
    func categoryTabBarStyle(_ style: some CategoryTabBarStyle) -> some View {
        environment(\.categoryTabBarStyle, style)
    }
}

extension CategoryTabBarStyle where Self == DefaultCategoryTabBarStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultCategoryTabBarStyle { .init() }
}
