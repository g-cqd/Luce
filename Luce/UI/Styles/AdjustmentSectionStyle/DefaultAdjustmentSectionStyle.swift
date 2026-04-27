import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor adjustment
/// section chrome shared by ColorSection, LightSection, OpticsSection,
/// EffectsSection, FilmSection, and RAWSection.
///
/// | Original literal                          | Token path              | Value |
/// |-------------------------------------------|-------------------------|-------|
/// | `VStack(alignment: .leading, spacing: 10)`| `tokens.spacing.sm`     | 10    |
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
