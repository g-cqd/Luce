import SwiftUI
import UIKit

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      PhotoCarousel
// Path:           Luce/Views/Components/PhotoCarousel.swift
// Style kind:     container (lazy thumbnail strip)
// Configuration semantic fields:
//   - count: Int
//   - thumbnail: (Int) -> AnyView       (index-keyed thumbnail factory)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-thumbnail label lives on each AssetThumbnailButton;
//     the carousel itself is a transparent scroll host
// Tokens used in default style (before/after):
//   - LazyHStack spacing 6       → tokens.spacing.xxs
//   - .padding.horizontal 12     → tokens.spacing.m
//   - .padding.vertical 4        → tokens.spacing.xs
// Invariants not to move into styles:
//   - Laziness is load-bearing: libraries have O(10³) thumbnails.
//     Styles MUST iterate `0..<count` via `ForEach` + call the
//     `thumbnail(index)` closure — never collect into an Array first.
//   - The shell wires isActive / isEdited / onSelect inside the
//     closure; styles never see PHAsset / PhotoLibraryProvider.
//   - CompactLibrarySection (Phase 2.8) reuses this style — strip
//     layout decisions are centralized here.
// Variants to author (Phase 5):
//   - .paged     # USER: TabView-based paged carousel (1 asset / page)
//   - .grid3     # USER: LazyVGrid 3-column grid
//   - .vertical  # USER: LazyVStack column for a side panel
//   - .snap      # USER: scrollTargetBehavior(.viewAligned) snap
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [empty, few-items, many-items, active-highlighted]
// ─────────────────────────────────────────────────────────────────────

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
