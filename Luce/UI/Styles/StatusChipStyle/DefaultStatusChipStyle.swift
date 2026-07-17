import SwiftUI

/// Capsule chip with an optional leading glyph + caption2 uppercase
/// text. The 3pt vertical padding is a typographic fit against the
/// caption2 line metric — it falls between `hairline` (2) and `xs` (4)
/// on the scale and isn't a candidate for tokenization.
struct DefaultStatusChipStyle: StatusChipStyle {
    @Environment(\.designTokens) private var tokens
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    /// Tinted capsule fill bumped ~2× under Increase Contrast so the
    /// chip's coloured surface stays distinct from its background.
    private var chipFillOpacity: Double {
        let base = tokens.opacity.chipFill
        return colorSchemeContrast == .increased ? min(1.0, base * 2.0) : base
    }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: tokens.spacing.xs) {
            if let systemImage = configuration.systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(configuration.text)
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.4)
        }
        .foregroundStyle(.tint)
        .padding(.horizontal, tokens.spacing.s)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(.tint.opacity(chipFillOpacity))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(configuration.text)
    }
}

#Preview("StatusChip · light") {
    PreviewSurface(.plain) {
        VStack(spacing: 16) {
            StatusChip("Modified", systemImage: "pencil").tint(.orange)
            StatusChip("New").tint(.purple)
            StatusChip("Error", systemImage: "exclamationmark.triangle").tint(.red)
        }
    }
}

#Preview("StatusChip · dark") {
    PreviewSurface(.plain) {
        VStack(spacing: 16) {
            StatusChip("Modified", systemImage: "pencil").tint(.orange)
            StatusChip("New").tint(.purple)
            StatusChip("Error", systemImage: "exclamationmark.triangle").tint(.red)
        }
    }
    .preferredColorScheme(.dark)
}
