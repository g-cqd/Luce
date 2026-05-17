import SwiftUI
import UIKit

/// Phase-3 baseline — reproduces the pre-refactor `AssetThumbnailButton.body`.
///
/// verbatim: a plain `Button` whose label is the thumbnail clipped to a
/// rounded rect (radius `tokens.radius.s`), topTrailing pencil glyph when
/// edited, and a 2pt accent stroke on the same shape when active. The
/// placeholder is a tinted rounded rect with a dimmed `photo` glyph at
/// its center.
///
/// Literals still outside the token scale (edited-glyph padding `3`,
/// placeholder corner radius `14`, placeholder fill `0.08`, stroke width
/// `tokens.stroke.selection`) stay inline or route to tokens where a
/// matching entry exists. Promoting the remaining literals is a Tier-1
/// cleanup.
struct DefaultAssetThumbnailButtonStyle: AssetThumbnailButtonStyle {
    @Environment(\.designTokens) private var tokens
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    /// Empty-thumbnail placeholder fill. Bumped under Increase
    /// Contrast so the rectangle stays perceptible against complex
    /// backgrounds (HIG: provide a higher contrast scheme when
    /// Increase Contrast is on).
    private var placeholderFillOpacity: Double {
        colorSchemeContrast == .increased ? 0.20 : 0.08
    }

    func makeBody(configuration: Configuration) -> some View {
        // No outer container or background — the thumbnail itself is the
        // entire button surface. Active state is communicated by a tinted
        // ring on the same shape as the thumbnail clip, so nothing extra
        // is added vertically.
        Button(action: configuration.action) {
            thumbnailContent(for: configuration)
                .frame(width: configuration.thumbnailEdge, height: configuration.thumbnailEdge)
                .clipShape(RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if configuration.isEdited {
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.white, tokens.colors.accent)
                            .padding(3)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                        .strokeBorder(
                            configuration.isActive ? tokens.colors.accent : Color.clear,
                            lineWidth: tokens.stroke.selection
                        )
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func thumbnailContent(for configuration: Configuration) -> some View {
        if let thumbnail = configuration.thumbnail {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous)
                .fill(.primary.opacity(placeholderFillOpacity))
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(tokens.colors.textSecondary)
                }
        }
    }
}

private func _assetThumbnailPreviewImage(color: UIColor) -> UIImage {
    let size = CGSize(width: 96, height: 96)
    let renderer = UIGraphicsImageRenderer(size: size)
    return renderer.image { ctx in
        color.setFill()
        ctx.fill(CGRect(origin: .zero, size: size))
    }
}

#Preview("AssetThumbnailButton · states") {
    PreviewSurface(.plain) {
        HStack(spacing: 12) {
            DefaultAssetThumbnailButtonStyle().makeBody(
                configuration: AssetThumbnailButtonStyleConfiguration(
                    thumbnail: _assetThumbnailPreviewImage(color: .systemTeal),
                    thumbnailEdge: 64,
                    isActive: false,
                    isEdited: false,
                    action: {}
                ))
            DefaultAssetThumbnailButtonStyle().makeBody(
                configuration: AssetThumbnailButtonStyleConfiguration(
                    thumbnail: _assetThumbnailPreviewImage(color: .systemOrange),
                    thumbnailEdge: 64,
                    isActive: true,
                    isEdited: false,
                    action: {}
                ))
            DefaultAssetThumbnailButtonStyle().makeBody(
                configuration: AssetThumbnailButtonStyleConfiguration(
                    thumbnail: _assetThumbnailPreviewImage(color: .systemPurple),
                    thumbnailEdge: 64,
                    isActive: false,
                    isEdited: true,
                    action: {}
                ))
            DefaultAssetThumbnailButtonStyle().makeBody(
                configuration: AssetThumbnailButtonStyleConfiguration(
                    thumbnail: nil,
                    thumbnailEdge: 64,
                    isActive: false,
                    isEdited: false,
                    action: {}
                ))
        }
    }
}
