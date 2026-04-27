import SwiftUI
import UIKit

/// Phase-3 baseline — reproduces the pre-refactor `PhotoCarousel.body`
/// verbatim: a horizontal `ScrollView` hugging a `LazyHStack` of
/// thumbnails with `tokens.spacing.xxs` (6pt) between items, padded
/// `tokens.spacing.m` (12pt) horizontally and `tokens.spacing.xs` (4pt)
/// vertically so the strip is only as tall as a thumbnail plus a small
/// amount of breathing room from the parent drawer.
struct DefaultPhotoCarouselStyle: PhotoCarouselStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // Tight spacing between thumbnails; the LazyHStack hugs them so the
        // carousel as a whole is only as tall as the thumbnail plus a few
        // points of vertical breathing room from the parent drawer.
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
