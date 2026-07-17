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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any CategoryTabBarStyle` alone would hide them.
private struct _CategoryTabBarStyleHost<S: CategoryTabBarStyle>: View {
    let style: S
    let configuration: CategoryTabBarStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `CategoryTabBarStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
