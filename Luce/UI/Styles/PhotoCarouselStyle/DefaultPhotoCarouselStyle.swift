import SwiftUI
import UIKit

/// Horizontal `ScrollView` hugging a `LazyHStack` of thumbnails. The
/// `LazyHStack` is the height anchor — the strip is only as tall as a
/// thumbnail plus the small vertical pad, so the parent drawer can
/// size to it without a fixed-height frame.
struct DefaultPhotoCarouselStyle: PhotoCarouselStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: tokens.spacing.xxs) {
                ForEach(0..<configuration.count, id: \.self) { index in
                    configuration.thumbnail(index)
                }
            }
            .padding(.horizontal, tokens.spacing.m)
            .padding(.vertical, tokens.spacing.xs)
        }
    }
}

#if DEBUG
    private func _photoCarouselPreviewThumbnail(index: Int, activeIndex: Int) -> AnyView {
        let palette: [UIColor] = [
            .systemTeal, .systemOrange, .systemPurple, .systemPink, .systemIndigo, .systemMint,
        ]
        let color = palette[index % palette.count]
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 96, height: 96))
        let image = renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: CGSize(width: 96, height: 96)))
        }
        return AnyView(
            DefaultAssetThumbnailButtonStyle().makeBody(
                configuration: AssetThumbnailButtonStyleConfiguration(
                    thumbnail: image,
                    thumbnailEdge: 64,
                    isActive: index == activeIndex,
                    isEdited: index == activeIndex + 1,
                    action: {}
                ))
        )
    }

    #Preview("PhotoCarousel · light") {
        PreviewSurface(.plain, padding: 0) {
            DefaultPhotoCarouselStyle().makeBody(
                configuration: PhotoCarouselStyleConfiguration(
                    count: 12,
                    thumbnail: { index in _photoCarouselPreviewThumbnail(index: index, activeIndex: 2) }
                )
            )
            .frame(height: 80)
        }
    }

    #Preview("PhotoCarousel · dark") {
        PreviewSurface(.plain, padding: 0) {
            DefaultPhotoCarouselStyle().makeBody(
                configuration: PhotoCarouselStyleConfiguration(
                    count: 12,
                    thumbnail: { index in _photoCarouselPreviewThumbnail(index: index, activeIndex: 2) }
                )
            )
            .frame(height: 80)
        }
        .preferredColorScheme(.dark)
    }
#endif
