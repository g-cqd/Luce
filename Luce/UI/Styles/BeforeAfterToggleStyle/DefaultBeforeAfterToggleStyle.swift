import SwiftUI

/// Icon-only pill matching `DefaultFastPreviewToggleStyle`'s 28×28 tap
/// target and tinted rounded-rect fill so the two toolbar toggles read
/// as a matched set. Press feedback rides on a nested `ButtonStyle`
/// where the `isPressed` bit is available.
///
/// Glyph semantics: `eye.fill` (open eye) when showing the untouched
/// source — the user is seeing the unedited photo; `eye` (outline) when
/// edits are visible. The fill weight matches the meaning.
struct DefaultBeforeAfterToggleStyle: BeforeAfterToggleStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Button(action: configuration.action) {
            Label(
                configuration.isShowingBefore ? "Showing Original" : "Showing Edits",
                systemImage: configuration.isShowingBefore ? "eye.fill" : "eye"
            )
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressStyle(isActive: configuration.isShowingBefore, tokens: tokens))
        .accessibilityLabel(
            configuration.isShowingBefore
                ? "Show Edited Photo"
                : "Show Original Photo"
        )
        .accessibilityValue(configuration.isShowingBefore ? "Showing original" : "Showing edits")
        .accessibilityHint(
            configuration.isShowingBefore
                ? "Double-tap to switch back to your edits"
                : "Double-tap to preview the unedited photo")
    }

    /// Press-feedback `ButtonStyle`. Nested so unrelated call sites
    /// can't reuse it.
    private struct PressStyle: ButtonStyle {
        let isActive: Bool
        let tokens: DesignTokens

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 28, minHeight: 28)
                .padding(.horizontal, tokens.spacing.xxs)
                .padding(.vertical, tokens.spacing.xs)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.tint.opacity(configuration.isPressed ? 0.32 : 0.22))
                    }
                }
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .opacity(configuration.isPressed ? 0.7 : 1.0)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .animation(.easeOut(duration: 0.12), value: isActive)
        }
    }
}

#Preview("BeforeAfterToggle · states") {
    PreviewSurface {
        HStack(spacing: 16) {
            DefaultBeforeAfterToggleStyle().makeBody(
                configuration: BeforeAfterToggleStyleConfiguration(
                    isShowingBefore: true, action: {}
                ))
            DefaultBeforeAfterToggleStyle().makeBody(
                configuration: BeforeAfterToggleStyleConfiguration(
                    isShowingBefore: false, action: {}
                ))
        }
        .tint(.orange)
    }
}

#Preview("BeforeAfterToggle · dark") {
    PreviewSurface {
        HStack(spacing: 16) {
            DefaultBeforeAfterToggleStyle().makeBody(
                configuration: BeforeAfterToggleStyleConfiguration(
                    isShowingBefore: true, action: {}
                ))
            DefaultBeforeAfterToggleStyle().makeBody(
                configuration: BeforeAfterToggleStyleConfiguration(
                    isShowingBefore: false, action: {}
                ))
        }
        .tint(.orange)
    }
    .preferredColorScheme(.dark)
}
