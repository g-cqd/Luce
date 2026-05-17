import SwiftUI

/// Paints a single thumbnail button in the photo carousel.
///
/// The shell
/// owns the async `PHCachingImageManager` fetch, the scaled thumbnail
/// size, and the tap callback; styles decide corner rounding, selection
/// ring, edited-indicator placement, and the fetch-in-flight placeholder.
@MainActor @preconcurrency
protocol AssetThumbnailButtonStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = AssetThumbnailButtonStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
