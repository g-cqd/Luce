import SwiftUI

/// Phase-2 baseline — reproduces the pre-refactor `FastPreviewToggle` body.
///
/// verbatim. Renders an icon-only `sparkles` button with a 28×28 tap
/// target, 6/4pt insets (`tokens.spacing.xxs` / `.xs`), and a tinted
/// rounded-rect fill when active. Press feedback (darker fill +
/// reduced-opacity label) rides on a nested `ButtonStyle` so the
/// `isPressed` bit is available.
///
/// Literals not yet in the token scale (corner radius 8pt, 28pt tap target,
/// 0.22 / 0.32 tint opacity, 0.12s press animation, 0.7 press alpha) stay
/// as in-file constants — promoting them into `DesignTokens` is a Tier-1
/// cleanup, not a Phase-2 concern.
struct DefaultFastPreviewToggleStyle: FastPreviewToggleStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Button(action: configuration.action) {
            Label(
                configuration.isActive ? "Showing Fast Preview" : "Showing RAW Decode",
                systemImage: "hare"
            )
        }
        .buttonStyle(PressStyle(isActive: configuration.isActive, tokens: tokens))
        .accessibilityLabel("Fast Preview")
        .accessibilityValue(configuration.isActive ? "On" : "Off")
        .accessibilityHint(
            configuration.isActive
                ? "Tap to decode the raw sensor data instead of the camera's embedded preview"
                : "Tap to switch back to the camera's embedded preview")
    }

    /// Press-feedback `ButtonStyle` lifted verbatim from the pre-refactor.
    ///
    /// private `FastPreviewToggleStyle`. Kept nested so it cannot be
    /// accessed or reused by unrelated call sites.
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

#Preview("FastPreviewToggle · states") {
    PreviewSurface {
        HStack(spacing: 16) {
            DefaultFastPreviewToggleStyle().makeBody(
                configuration: FastPreviewToggleStyleConfiguration(
                    isActive: true, action: {}
                ))
            DefaultFastPreviewToggleStyle().makeBody(
                configuration: FastPreviewToggleStyleConfiguration(
                    isActive: false, action: {}
                ))
        }
        .tint(.orange)
    }
}

#Preview("FastPreviewToggle · dark") {
    PreviewSurface {
        HStack(spacing: 16) {
            DefaultFastPreviewToggleStyle().makeBody(
                configuration: FastPreviewToggleStyleConfiguration(
                    isActive: true, action: {}
                ))
            DefaultFastPreviewToggleStyle().makeBody(
                configuration: FastPreviewToggleStyleConfiguration(
                    isActive: false, action: {}
                ))
        }
        .tint(.orange)
    }
    .preferredColorScheme(.dark)
}
