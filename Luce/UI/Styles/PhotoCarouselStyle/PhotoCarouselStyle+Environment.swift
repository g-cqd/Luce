import SwiftUI

extension EnvironmentValues {
    @Entry var photoCarouselStyle: any PhotoCarouselStyle = DefaultPhotoCarouselStyle()
}

extension View {
    /// Apply a `PhotoCarouselStyle` to every `PhotoCarousel` in this
    /// subtree.
    func photoCarouselStyle(_ style: some PhotoCarouselStyle) -> some View {
        environment(\.photoCarouselStyle, style)
    }
}

extension PhotoCarouselStyle where Self == DefaultPhotoCarouselStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultPhotoCarouselStyle { .init() }
}
