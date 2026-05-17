import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ExportPreviewSurface
// Path:           Luce/Features/Export/Components/ExportPreviewSurface.swift
// Style kind:     display (Form-embedded preview / placeholder)
// Configuration semantic fields:
//   - previewImage: CGImage?    (nil while pipeline produces first frame)
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Export preview" | "Preparing export preview"
//   - traits: .image / .updatesFrequently (while loading)
// Tokens used in default style (before/after):
//   - cornerRadius 10         → tokens.radius.s
//   - chipFill placeholder    → tokens.opacity.chipFill × colors.textSecondary
//   - listRowInsets 8/8/8/8   → tokens.spacing.s
//   - 220pt max height / 160pt placeholder — literal (aspect-ratio deps)
// Invariants not to move into styles:
//   - The Form/listRow chrome MUST be preserved so the preview sits
//     flush in its enclosing Section without cell chrome.
// Variants to author (Phase 5):
//   - .gallery       # USER: full-width, no rounding
//   - .shadowRing    # USER: drop-shadow around image
//   - .shimmer       # USER: shimmering placeholder
//   - .checker       # USER: checkerboard for transparent PNG
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [loading-placeholder, image-present]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ExportPreviewSurface` variant.
///
/// # USER: craft your design here
///
/// Ideas: a full-width preview with no corner rounding for a more
/// gallery-like feel, a taller placeholder with a shimmer effect, a
/// labeled caption below the image ("Preview"), a drop-shadow ring
/// around the image via `.shadow(radius: tokens.radius.xs)`, or a
/// checkerboard backdrop behind transparent PNGs. Stay in `tokens.*` so
/// the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomExportPreviewSurfaceStyle: ExportPreviewSurfaceStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Section {
                Group {
                    if let preview = configuration.previewImage {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: 260)
                            .clipShape(
                                RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous)
                            )
                            .shadow(
                                color: .black.opacity(tokens.opacity.chipFill), radius: tokens.radius.xs
                            )
                            .accessibilityLabel("Export preview")
                    } else {
                        RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous)
                            .fill(tokens.colors.surfaceElevated)
                            .frame(height: 200)
                            .overlay { ProgressView() }
                            .accessibilityLabel("Preparing export preview")
                    }
                }
                .listRowInsets(
                    EdgeInsets(
                        top: tokens.spacing.m,
                        leading: tokens.spacing.m,
                        bottom: tokens.spacing.m,
                        trailing: tokens.spacing.m
                    )
                )
                .listRowBackground(Color.clear)
            }
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · placeholder") {
        Form {
            UserCustomExportPreviewSurfaceStyle().makeBody(
                configuration: ExportPreviewSurfaceStyleConfiguration(
                    previewImage: nil
                ))
        }
    }

    #Preview("UserCustom · placeholder · dark") {
        Form {
            UserCustomExportPreviewSurfaceStyle().makeBody(
                configuration: ExportPreviewSurfaceStyleConfiguration(
                    previewImage: nil
                ))
        }
        .preferredColorScheme(.dark)
    }

#endif
