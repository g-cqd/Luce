import SwiftUI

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
