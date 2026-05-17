import SwiftUI
import UIKit

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      AssetThumbnailButton
// Path:           Luce/Views/Components/AssetThumbnailButton.swift
// Style kind:     display (tap-surface)
// Configuration semantic fields:
//   - thumbnail: UIImage?
//   - thumbnailEdge: CGFloat
//   - isActive: Bool
//   - isEdited: Bool
//   - action: () -> Void
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: caller-supplied asset label on the outer Button
//   - traits: .isButton; styles must keep the Button as the root
// Tokens used in default style (before/after):
//   - corner radius            → tokens.radius.s
//   - edited-glyph padding 3   → literal (Tier-1 token cleanup)
//   - placeholder corner r 14  → literal (Tier-1 token cleanup)
//   - placeholder fill 0.08    → literal (Tier-1 token cleanup)
//   - active ring width        → tokens.stroke.selection
//   - active ring colour       → tokens.colors.accent
// Invariants not to move into styles:
//   - Async PHCachingImageManager fetch is shell-owned; styles never
//     trigger a fetch from makeBody.
//   - thumbnailEdge is shell-derived (@ScaledMetric) — never mutate.
//   - Tap target must wrap the *full* thumbnail surface so muscle
//     memory from a photo-roll grid transfers.
// Variants to author (Phase 5):
//   - .circular       # USER: Circle clip + circular ring
//   - .wideRing       # USER: 2× stroke.selection accent ring
//   - .editedCapsule  # USER: bottom-leading "Edited" capsule label
//   - .shimmerEmpty   # USER: shimmer placeholder instead of photo glyph
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [idle, active, edited, placeholder]
// ─────────────────────────────────────────────────────────────────────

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

#if DEBUG_STYLE_TEMPLATE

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

    // MARK: - Previews

    private func _userCustomAssetThumbnailPreviewImage(color: UIColor) -> UIImage {
        let size = CGSize(width: 96, height: 96)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private struct _UserCustomAssetThumbnailButtonPreviewHost: View {
        var body: some View {
            HStack(spacing: 12) {
                UserCustomAssetThumbnailButtonStyle().makeBody(
                    configuration: AssetThumbnailButtonStyleConfiguration(
                        thumbnail: _userCustomAssetThumbnailPreviewImage(color: .systemTeal),
                        thumbnailEdge: 64,
                        isActive: false,
                        isEdited: false,
                        action: {}
                    ))
                UserCustomAssetThumbnailButtonStyle().makeBody(
                    configuration: AssetThumbnailButtonStyleConfiguration(
                        thumbnail: _userCustomAssetThumbnailPreviewImage(color: .systemOrange),
                        thumbnailEdge: 64,
                        isActive: true,
                        isEdited: false,
                        action: {}
                    ))
                UserCustomAssetThumbnailButtonStyle().makeBody(
                    configuration: AssetThumbnailButtonStyleConfiguration(
                        thumbnail: _userCustomAssetThumbnailPreviewImage(color: .systemPurple),
                        thumbnailEdge: 64,
                        isActive: false,
                        isEdited: true,
                        action: {}
                    ))
                UserCustomAssetThumbnailButtonStyle().makeBody(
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

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomAssetThumbnailButtonPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomAssetThumbnailButtonPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
