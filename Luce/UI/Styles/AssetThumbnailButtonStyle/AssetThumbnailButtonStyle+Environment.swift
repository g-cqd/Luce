import SwiftUI

extension EnvironmentValues {
    @Entry var assetThumbnailButtonStyle: AnyAssetThumbnailButtonStyle =
        AnyAssetThumbnailButtonStyle(
            DefaultAssetThumbnailButtonStyle())
}

extension View {
    /// Apply an `AssetThumbnailButtonStyle` to every `AssetThumbnailButton`
    /// in this subtree.
    func assetThumbnailButtonStyle(_ style: some AssetThumbnailButtonStyle) -> some View {
        environment(\.assetThumbnailButtonStyle, AnyAssetThumbnailButtonStyle(style))
    }
}

extension AssetThumbnailButtonStyle where Self == DefaultAssetThumbnailButtonStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAssetThumbnailButtonStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any AssetThumbnailButtonStyle` alone would hide them.
private struct _AssetThumbnailButtonStyleHost<S: AssetThumbnailButtonStyle>: View {
    let style: S
    let configuration: AssetThumbnailButtonStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `AssetThumbnailButtonStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyAssetThumbnailButtonStyle: AssetThumbnailButtonStyle {
    private let _body: @MainActor (AssetThumbnailButtonStyleConfiguration) -> AnyView

    init<S: AssetThumbnailButtonStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_AssetThumbnailButtonStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
