import SwiftUI

/// Slot for a designer-authored `AssetThumbnailButton` variant.
///
/// # USER: craft your design here
///
/// Ideas: a circular thumbnail (swap `RoundedRectangle` for `Circle`),
/// an edited-indicator that sits `bottomLeading` with a filled capsule
/// label ("Edited"), a wider accent ring (`tokens.stroke.selection * 2`),
/// a shimmer placeholder instead of the tinted photo glyph, or a
/// drop-shadow ring for active state. Stay in `tokens.*` so the variant
/// participates in theme swaps.
struct UserCustomAssetThumbnailButtonStyle: AssetThumbnailButtonStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        Button(action: configuration.action) {
            thumbnailContent(for: configuration)
                .frame(width: configuration.thumbnailEdge, height: configuration.thumbnailEdge)
                .clipShape(Circle())
                .overlay(alignment: .bottomTrailing) {
                    if configuration.isEdited {
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.white, tokens.colors.accent)
                            .padding(tokens.spacing.hairline)
                    }
                }
                .overlay(
                    Circle()
                        .strokeBorder(
                            configuration.isActive ? tokens.colors.accent : Color.clear,
                            lineWidth: tokens.stroke.selection * 2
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
            Circle()
                .fill(tokens.colors.surfaceElevated)
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(tokens.colors.textSecondary)
                }
        }
    }
}
