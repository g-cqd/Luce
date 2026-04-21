import SwiftUI

extension EnvironmentValues {
    @Entry var assetThumbnailButtonStyle: any AssetThumbnailButtonStyle = DefaultAssetThumbnailButtonStyle()
}

extension View {
    /// Apply an `AssetThumbnailButtonStyle` to every `AssetThumbnailButton`
    /// in this subtree.
    func assetThumbnailButtonStyle(_ style: some AssetThumbnailButtonStyle) -> some View {
        environment(\.assetThumbnailButtonStyle, style)
    }
}

extension AssetThumbnailButtonStyle where Self == DefaultAssetThumbnailButtonStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAssetThumbnailButtonStyle { .init() }
}
