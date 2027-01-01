import SwiftUI
import UIKit

/// Plain `Button` whose label is a rounded-rect-clipped thumbnail.
/// Active state is communicated by a tinted stroke on the same clip
/// shape rather than an outer ring, so the row's vertical rhythm
/// doesn't shift between selected/unselected states.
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

#if DEBUG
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
#endif
