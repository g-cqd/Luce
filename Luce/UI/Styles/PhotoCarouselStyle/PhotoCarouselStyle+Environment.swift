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

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _PhotoCarouselStyleHost<S: PhotoCarouselStyle>: View {
    let style: S
    let configuration: PhotoCarouselStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `PhotoCarouselStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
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
