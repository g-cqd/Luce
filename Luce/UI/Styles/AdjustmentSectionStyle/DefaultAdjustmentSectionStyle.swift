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
