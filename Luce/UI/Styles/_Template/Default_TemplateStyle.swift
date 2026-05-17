#if DEBUG_STYLE_TEMPLATE
    import SwiftUI

    /// Baseline `_TemplateStyle`.
    ///
    /// Draws the component with today's pixels
    /// exactly — no normalization, no design pass. The point of Phase 0 is to
    /// establish the shell/style seam without changing the surface the user
    /// sees; design changes land in separate, reviewable commits.
    ///
    /// Reads tokens from `\.designTokens` (equivalently `\.theme.tokens`) so
    /// the style participates in theme swaps without forcing the shell to
    /// re-pass values.
    struct Default_TemplateStyle: _TemplateStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // REPLACE: port the existing component body here verbatim. Keep
            // the literal values that lived in the shell (paddings, radii,
            // colors) on the first pass; normalize to `tokens.*` in a
            // follow-up commit with a visible diff.
            Text(configuration.label)
                .padding(.horizontal, tokens.spacing.sm)
                .padding(.vertical, tokens.spacing.xxs)
                .background(
                    RoundedRectangle(cornerRadius: tokens.radius.s)
                        .fill(tokens.colors.surfaceElevated)
                )
                .foregroundStyle(
                    configuration.isEnabled
                        ? tokens.colors.textPrimary
                        : tokens.colors.textSecondary
                )
        }
    }
#endif
