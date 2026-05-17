import SwiftUI

/// Baseline `BeforeAfterToggle` visual — an icon-only pill matching the.
///
/// `FastPreviewToggle` 28×28 tap target, tokenized insets, and tinted
/// rounded-rect fill when active. The nested `ButtonStyle` surfaces the
/// `isPressed` bit so press feedback (darker fill + 0.7 alpha label)
/// reads on tap.
///
/// Glyphs:
/// - `showingBefore == true`  → `eye.fill`   (eye open, you're seeing
///   the untouched source)
/// - `showingBefore == false` → `eye`        (eye outline, edits visible)
///
/// Literals not yet in `DesignTokens` (corner radius 8pt, 28pt tap
/// target, 0.22 / 0.32 tint opacity, 0.12s press animation, 0.7 press
/// alpha) match `DefaultFastPreviewToggleStyle` verbatim so the two
/// toolbar toggles read as a set.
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

    /// Press-feedback `ButtonStyle`.
    ///
    /// Kept nested so unrelated call sites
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
