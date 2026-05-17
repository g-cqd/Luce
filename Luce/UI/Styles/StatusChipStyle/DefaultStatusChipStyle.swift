import SwiftUI

/// Phase-0 baseline — draws the chip exactly as the pre-refactor inline
/// body did.
///
/// Literals migrated to tokens where the Phase-0 scale matches the
/// original values verbatim:
///
/// | Original literal            | Token path                 | Value |
/// |-----------------------------|----------------------------|-------|
/// | `HStack(spacing: 4)`        | `tokens.spacing.xs`        | 4     |
/// | `.padding(.horizontal, 8)`  | `tokens.spacing.s`         | 8     |
/// | `.tint.opacity(0.15)`       | `tokens.opacity.chipFill`  | 0.15  |
///
/// The vertical padding of 3pt is kept as a literal — it falls between
/// `hairline` (2) and `xs` (4) on the current scale and exists to
/// fine-tune the capsule's vertical metrics against the caption2
/// typography. Normalizing it belongs in a later design pass, not this
/// refactor.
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
