#if DEBUG_STYLE_TEMPLATE
    import SwiftUI

    /// Designer-authored variant slot.
    ///
    /// The Phase-5 goal is to let a non-engineer
    /// drop a new file like this alongside the default and flip the environment
    /// style to it — no presenter or shell edit required.
    ///
    /// # USER: craft your design here
    ///
    /// 1. Rename this type to `<YourName>_<Component>Style` (e.g.
    ///    `Brutalist_StatusChipStyle`).
    /// 2. Pull tokens via `@Environment(\.designTokens)` or reach for
    ///    `\.theme.tokens` if you want to vary with the outer theme axis.
    /// 3. Use only fields from `Configuration` for semantic inputs; do not
    ///    touch presenter state or document models.
    struct UserCustom_TemplateStyle: _TemplateStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Text(configuration.label)
                .font(.headline)
                .padding(tokens.spacing.m)
                .overlay(
                    RoundedRectangle(cornerRadius: tokens.radius.m)
                        .stroke(tokens.colors.accent, lineWidth: tokens.stroke.selection)
                )
        }
    }
#endif
