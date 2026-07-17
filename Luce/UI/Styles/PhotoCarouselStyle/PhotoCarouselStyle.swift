import SwiftUI

/// Paints the photo-library carousel.
///
/// The shell resolves asset bindings and the thumbnail factory; the
/// style decides the container arrangement (linear strip, paged, grid,
/// vertical column, …) and the padding around it.
@MainActor @preconcurrency
protocol PhotoCarouselStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = PhotoCarouselStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
