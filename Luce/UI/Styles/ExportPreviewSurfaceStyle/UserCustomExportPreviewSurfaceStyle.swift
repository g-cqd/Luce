#if DEBUG
    import SwiftUI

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
#endif
