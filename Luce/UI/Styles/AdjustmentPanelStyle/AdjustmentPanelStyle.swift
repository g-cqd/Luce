import SwiftUI

/// Draws an `AdjustmentPanel` given its semantic `Configuration`.
///
/// Governs the vertical arrangement of the `CategoryTabBar` above the
/// selected adjustment section and the inner padding around the
/// section body. Selection state, capability filtering, transition
/// wiring, and cross-fade animation stay shell-owned.
@MainActor @preconcurrency
protocol AdjustmentPanelStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = AdjustmentPanelStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
