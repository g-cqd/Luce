import SwiftUI

extension EnvironmentValues {
    @Entry var photoCarouselStyle: AnyPhotoCarouselStyle = AnyPhotoCarouselStyle(
        DefaultPhotoCarouselStyle())
}

extension View {
    /// Apply a `PhotoCarouselStyle` to every `PhotoCarousel` in this
    /// subtree.
    func photoCarouselStyle(_ style: some PhotoCarouselStyle) -> some View {
        environment(\.photoCarouselStyle, AnyPhotoCarouselStyle(style))
    }
}

extension PhotoCarouselStyle where Self == DefaultPhotoCarouselStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultPhotoCarouselStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any PhotoCarouselStyle` alone would hide them.
private struct _PhotoCarouselStyleHost<S: PhotoCarouselStyle>: View {
    let style: S
    let configuration: PhotoCarouselStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PhotoCarouselStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyPhotoCarouselStyle: PhotoCarouselStyle {
    private let _body: @MainActor (PhotoCarouselStyleConfiguration) -> AnyView

    init<S: PhotoCarouselStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_PhotoCarouselStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
