import SwiftUI

/// Shared adjustment-section chrome: leading-aligned VStack with
/// `tokens.spacing.sm` between rows. Used by every editor section
/// (Color, Light, Optics, Effects, Film, RAW).
struct DefaultAdjustmentSectionStyle: AdjustmentSectionStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.sm) {
            configuration.content
        }
    }
}

#Preview("AdjustmentSection · light") {
    PreviewSurface(.plain, padding: 16) {
        DefaultAdjustmentSectionStyle().makeBody(
            configuration: AdjustmentSectionStyleConfiguration(
                content: AnyView(
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Exposure").font(.subheadline)
                        Text("Contrast").font(.subheadline)
                        Text("Highlights").font(.subheadline)
                        Toggle("Auto Tone", isOn: .constant(true))
                    }
                )
            ))
    }
}

#Preview("AdjustmentSection · dark") {
    PreviewSurface(.plain, padding: 16) {
        DefaultAdjustmentSectionStyle().makeBody(
            configuration: AdjustmentSectionStyleConfiguration(
                content: AnyView(
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Temperature").font(.subheadline)
                        Text("Tint").font(.subheadline)
                    }
                )
            ))
    }
    .preferredColorScheme(.dark)
}
