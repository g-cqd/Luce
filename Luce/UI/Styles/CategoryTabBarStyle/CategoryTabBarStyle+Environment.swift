import SwiftUI

extension EnvironmentValues {
    @Entry var categoryTabBarStyle: AnyCategoryTabBarStyle =
        AnyCategoryTabBarStyle(DefaultCategoryTabBarStyle())
}

extension View {
    /// Apply a `CategoryTabBarStyle` to every `CategoryTabBar` in
    /// this subtree.
    func categoryTabBarStyle(_ style: some CategoryTabBarStyle) -> some View {
        environment(\.categoryTabBarStyle, AnyCategoryTabBarStyle(style))
    }
}

extension CategoryTabBarStyle where Self == DefaultCategoryTabBarStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultCategoryTabBarStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _CategoryTabBarStyleHost<S: CategoryTabBarStyle>: View {
    let style: S
    let configuration: CategoryTabBarStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `CategoryTabBarStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyCategoryTabBarStyle: CategoryTabBarStyle {
    private let _body: @MainActor (CategoryTabBarStyleConfiguration) -> AnyView

    init<S: CategoryTabBarStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_CategoryTabBarStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
