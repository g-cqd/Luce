import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor
/// `ExportFormatInfoCard.body` verbatim: a `Form` section titled
/// "Format Information" with a footnote-sized summary line followed by
/// four `LabeledContent` rows (Compression · Max Resolution · Alpha ·
/// Quality).
struct DefaultExportFormatInfoCardStyle: ExportFormatInfoCardStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Section("Format Information") {
            Text(configuration.settingsSummary)
                .font(.footnote)
                .foregroundStyle(tokens.colors.textSecondary)
            LabeledContent("Compression", value: configuration.compression)
            LabeledContent("Max Resolution", value: configuration.maxResolution)
            LabeledContent("Alpha", value: configuration.alpha)
            LabeledContent("Quality", value: configuration.quality)
        }
    }
}

#Preview("ExportFormatInfoCard · light") {
    Form {
        DefaultExportFormatInfoCardStyle().makeBody(
            configuration: ExportFormatInfoCardStyleConfiguration(
                settingsSummary: "HEIC · 85% quality · sRGB",
                compression: "Lossy",
                maxResolution: "Source size",
                alpha: "Not supported",
                quality: "0% – 100% adjustable"
            ))
    }
}

#Preview("ExportFormatInfoCard · dark") {
    Form {
        DefaultExportFormatInfoCardStyle().makeBody(
            configuration: ExportFormatInfoCardStyleConfiguration(
                settingsSummary: "DNG · 14-bit · Original color",
                compression: "Lossless",
                maxResolution: "Source size",
                alpha: "Preserved",
                quality: "Fixed"
            ))
    }
    .preferredColorScheme(.dark)
}
