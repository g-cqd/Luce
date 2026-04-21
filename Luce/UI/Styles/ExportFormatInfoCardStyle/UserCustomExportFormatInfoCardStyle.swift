import SwiftUI

/// Slot for a designer-authored `ExportFormatInfoCard` variant.
///
/// # USER: craft your design here
///
/// Ideas: a 2×2 grid of labeled chips instead of four `LabeledContent`
/// rows, a horizontally scrolling capability strip, an icon per row
/// (`doc.zipper` for compression, `photo` for alpha, etc.), a coloured
/// status dot next to each value, or a more compact inline
/// "HEIC · Lossy · 85%" pill. Stay in `tokens.*` so the variant
/// participates in theme swaps.
struct UserCustomExportFormatInfoCardStyle: ExportFormatInfoCardStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        Section("Format Information") {
            VStack(alignment: .leading, spacing: tokens.spacing.s) {
                Text(configuration.settingsSummary)
                    .font(.footnote)
                    .foregroundStyle(tokens.colors.textSecondary)

                HStack(spacing: tokens.spacing.s) {
                    chip(label: "Compression", value: configuration.compression)
                    chip(label: "Alpha", value: configuration.alpha)
                }
                HStack(spacing: tokens.spacing.s) {
                    chip(label: "Max Resolution", value: configuration.maxResolution)
                    chip(label: "Quality", value: configuration.quality)
                }
            }
        }
    }

    private func chip(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xxs) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(tokens.colors.textSecondary)
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(tokens.colors.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, tokens.spacing.xs)
        .padding(.horizontal, tokens.spacing.s)
        .background(
            RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                .fill(tokens.colors.textSecondary.opacity(tokens.opacity.chipFill))
        )
    }
}
