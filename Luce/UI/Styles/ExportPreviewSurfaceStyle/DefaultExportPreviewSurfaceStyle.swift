import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor.
///
/// `ExportPreviewSurface.body` verbatim: a resizable preview image
/// clipped to `tokens.radius.s` (10pt) with a 220pt max height, or a
/// tinted rounded-rect placeholder at 160pt with a centered
/// `ProgressView`. The whole thing is embedded inside a `Form` section
/// via `listRowInsets(tokens.spacing.s)` + `listRowBackground(.clear)`
/// so the preview sits flush without the usual cell chrome.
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
