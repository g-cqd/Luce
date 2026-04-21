import SwiftUI

/// Draws the fullscreen chrome around the edited canvas: backdrop, exit
/// affordance, and the show / hide transition that tracks chrome visibility.
///
/// The shell owns every fullscreen-lifecycle invariant (auto-hide timer,
/// tap-to-toggle routing, status-bar hiding, safe-area opt-out); styles
/// only paint.
@MainActor @preconcurrency
protocol FullscreenCanvasChromeStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = FullscreenCanvasChromeStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
