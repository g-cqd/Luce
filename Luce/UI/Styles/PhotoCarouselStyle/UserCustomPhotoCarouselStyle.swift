import SwiftUI

/// Slot for a designer-authored `PhotoCarousel` variant.
///
/// # USER: craft your design here
///
/// Ideas: a paged TabView carousel where each page is a single thumbnail
/// with title, a `LazyVGrid(columns: Array(repeating: .init(.flexible()),
/// count: 3))` grid for a compact library browser, a vertical
/// `LazyVStack` column for a side panel, a snap-to-thumbnail horizontal
/// scroll with `scrollTargetBehavior(.viewAligned)`, or a thumbnail-plus-
/// filmstrip hybrid. Stay in `tokens.*` so the variant participates in
/// theme swaps.
struct UserCustomPhotoCarouselStyle: PhotoCarouselStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: tokens.spacing.s) {
                ForEach(0..<configuration.count, id: \.self) { index in
                    configuration.thumbnail(index)
                }
            }
            .padding(.horizontal, tokens.spacing.l)
            .padding(.vertical, tokens.spacing.s)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }
}
