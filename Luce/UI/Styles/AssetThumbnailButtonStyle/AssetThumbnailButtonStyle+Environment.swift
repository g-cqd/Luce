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

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _AssetThumbnailButtonStyleHost<S: AssetThumbnailButtonStyle>: View {
    let style: S
    let configuration: AssetThumbnailButtonStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `AssetThumbnailButtonStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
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
