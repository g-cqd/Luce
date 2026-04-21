import SwiftUI

/// Draws a `CategoryTabBar` given its semantic `Configuration`.
///
/// Governs the full visual surface of the bar — scroll container,
/// pill chrome, per-item padding, selected / unselected color and
/// weight, and the SwiftUI accessibility trait that identifies the
/// active tab. Selection binding mutation and the selection haptic
/// are already wired into each item's `select` closure by the shell.
@MainActor @preconcurrency
protocol CategoryTabBarStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = CategoryTabBarStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
