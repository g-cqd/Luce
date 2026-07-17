import SwiftUI

/// Resizable preview image clipped to `tokens.radius.s` (220pt max),
/// or a tinted rounded-rect placeholder with a `ProgressView` while the
/// preview renders. Wrapped in a `Form` section with cleared list-row
/// chrome so the surface sits flush instead of inside the usual cell.
struct DefaultExportPreviewSurfaceStyle: ExportPreviewSurfaceStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Section {
            Group {
                if let preview = configuration.previewImage {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 220)
                        .clipShape(
                            RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                        )
                        .accessibilityLabel("Export preview")
                } else {
                    RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                        .fill(tokens.colors.textSecondary.opacity(tokens.opacity.chipFill))
                        .frame(height: 160)
                        .overlay { ProgressView() }
                        .accessibilityLabel("Preparing export preview")
                }
            }
            .listRowInsets(
                EdgeInsets(
                    top: tokens.spacing.s,
                    leading: tokens.spacing.s,
                    bottom: tokens.spacing.s,
                    trailing: tokens.spacing.s
                )
            )
            .listRowBackground(Color.clear)
        }
    }
}

#Preview("ExportPreviewSurface · placeholder") {
    Form {
        DefaultExportPreviewSurfaceStyle().makeBody(
            configuration: ExportPreviewSurfaceStyleConfiguration(
                previewImage: nil
            ))
    }
}

#Preview("ExportPreviewSurface · placeholder · dark") {
    Form {
        DefaultExportPreviewSurfaceStyle().makeBody(
            configuration: ExportPreviewSurfaceStyleConfiguration(
                previewImage: nil
            ))
    }
    .preferredColorScheme(.dark)
}
