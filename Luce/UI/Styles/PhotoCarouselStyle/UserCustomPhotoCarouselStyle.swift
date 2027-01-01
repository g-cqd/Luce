#if DEBUG
    import SwiftUI
    import UIKit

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

    #if DEBUG_STYLE_TEMPLATE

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

        // MARK: - Previews

        private func _userCustomPhotoCarouselPreviewThumbnail(
            index: Int, activeIndex: Int
        ) -> AnyView {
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

        #Preview("UserCustom · light") {
            PreviewSurface(.plain, padding: 0) {
                UserCustomPhotoCarouselStyle().makeBody(
                    configuration: PhotoCarouselStyleConfiguration(
                        count: 12,
                        thumbnail: { index in
                            _userCustomPhotoCarouselPreviewThumbnail(index: index, activeIndex: 2)
                        }
                    )
                )
                .frame(height: 80)
            }
        }

        #Preview("UserCustom · dark") {
            PreviewSurface(.plain, padding: 0) {
                UserCustomPhotoCarouselStyle().makeBody(
                    configuration: PhotoCarouselStyleConfiguration(
                        count: 12,
                        thumbnail: { index in
                            _userCustomPhotoCarouselPreviewThumbnail(index: index, activeIndex: 2)
                        }
                    )
                )
                .frame(height: 80)
            }
            .preferredColorScheme(.dark)
        }

    #endif
#endif
