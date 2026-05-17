import SwiftUI

/// Paints the portrait-compact bottom drawer container — the canvas +.
///
/// drawer composition that hosts the editor's action bar and adjustment
/// panel. The shell owns drag physics, detent math, library-open behavior,
/// and the `.offset(y:)` translation that keeps the slider subtree out of
/// the per-frame layout pass. Styles decide how the outer VStack + overlay
/// is composed and chromed.
@MainActor @preconcurrency
protocol BottomDrawerContainerStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = BottomDrawerContainerStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
