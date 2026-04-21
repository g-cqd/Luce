import SwiftUI

/// Slot for a designer-authored adjustment-section variant.
///
/// # USER: craft your design here
///
/// Ideas: a card / grouped-list treatment with a subtle surface
/// background + rounded corners, a hairline divider between rows,
/// tighter spacing for a dense "tape" layout, or an accent strip on
/// the leading edge. Stay in `tokens.*` so the variant participates
/// in theme swaps.
struct UserCustomAdjustmentSectionStyle: AdjustmentSectionStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        VStack(alignment: .leading, spacing: tokens.spacing.m) {
            configuration.content
        }
        .padding(tokens.spacing.m)
        .background(tokens.colors.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous))
    }
}
