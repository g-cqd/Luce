import SwiftUI

/// Slot for a designer-authored `BeforeAfterToggle` variant.
///
/// Copy the `makeBody` body from `DefaultBeforeAfterToggleStyle` as a
/// starting point, then diverge — swap the rounded-rect for a capsule,
/// try a labeled "BEFORE"/"AFTER" pill, or replace the eye glyphs with
/// `rectangle.lefthalf.inset.filled`. Pull scale values from
/// `\.designTokens` so a theme swap still propagates.
///
/// # USER: craft your design here

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomBeforeAfterToggleStyle: BeforeAfterToggleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here. Reference the semantic inputs
            // on `configuration` (isShowingBefore, action) and pull scale
            // values from `tokens` — never inline literals.
            Button(action: configuration.action) {
                Label(
                    configuration.isShowingBefore ? "Original" : "Edited",
                    systemImage: configuration.isShowingBefore ? "eye.fill" : "eye"
                )
                .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.tint)
            .padding(.horizontal, tokens.spacing.s)
            .padding(.vertical, tokens.spacing.xxs)
        }
    }

    // MARK: - Previews

    private struct _UserCustomBeforeAfterTogglePreviewHost: View {
        var body: some View {
            HStack(spacing: 16) {
                UserCustomBeforeAfterToggleStyle().makeBody(
                    configuration: BeforeAfterToggleStyleConfiguration(
                        isShowingBefore: true, action: {}
                    ))
                UserCustomBeforeAfterToggleStyle().makeBody(
                    configuration: BeforeAfterToggleStyleConfiguration(
                        isShowingBefore: false, action: {}
                    ))
            }
            .tint(.orange)
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface {
            _UserCustomBeforeAfterTogglePreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            _UserCustomBeforeAfterTogglePreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
