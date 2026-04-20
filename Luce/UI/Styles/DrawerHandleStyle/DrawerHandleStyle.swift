import SwiftUI

/// Draws a `DrawerHandle` given its semantic `Configuration`.
///
/// Shell owns: accessibility element + label + hint + traits (the
/// drawer's resize contract). Style owns: capsule shape, dimensions,
/// surrounding hit-area padding, fill treatment.
@MainActor @preconcurrency
protocol DrawerHandleStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = DrawerHandleStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
