import SwiftUI

/// Baseline `SliderEnableToggle` visual — a compact 20×20 circular
/// glyph that fits inside a slider's title row without crowding the
/// numeric field. Three visual states map to the three configuration
/// states:
///
/// - `.latent`    — outlined circle, tertiary foreground at reduced
///   opacity. Reads as "present but not currently meaningful".
/// - `.active`    — filled circle tinted with the ambient accent. The
///   parameter is applied.
/// - `.bypassed`  — slashed circle tinted secondary. The stored value
///   is preserved but the effect is suppressed.
///
/// The nested `ButtonStyle` surfaces the `isPressed` bit so press
/// feedback (0.7 alpha + small scale-down) works in the two
/// interactive states. In `.latent` the shell hands us a no-op action,
/// but we also `.allowsHitTesting(false)` so the control is plainly
/// non-interactive for assistive technologies.
struct DefaultSliderEnableToggleStyle: SliderEnableToggleStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Button(action: configuration.action) {
            Image(systemName: symbolName(for: configuration.state))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressStyle(state: configuration.state, tokens: tokens))
        .allowsHitTesting(configuration.state != .latent)
        .accessibilityLabel(accessibilityLabel(for: configuration.state))
        .accessibilityHint(accessibilityHint(for: configuration.state))
        .accessibilityAddTraits(configuration.state == .active ? .isSelected : [])
    }

    // MARK: - State → visual mapping

    private func symbolName(for state: Configuration.State) -> String {
        switch state {
            case .latent: "circle.dotted"
            case .active: "circle.fill"
            case .bypassed: "circle.slash"
        }
    }

    private func accessibilityLabel(for state: Configuration.State) -> String {
        switch state {
            case .latent: "Bypass (unavailable)"
            case .active: "Bypass adjustment"
            case .bypassed: "Reactivate adjustment"
        }
    }

    private func accessibilityHint(for state: Configuration.State) -> String {
        switch state {
            case .latent:
                "Move the slider to enable this toggle."
            case .active:
                "Double-tap to temporarily disable this adjustment while keeping its value."
            case .bypassed:
                "Double-tap to re-apply this adjustment."
        }
    }

    /// Press-feedback `ButtonStyle`.
    ///
    /// Nested so unrelated call sites
    /// can't reuse it.
    private struct PressStyle: ButtonStyle {
        let state: SliderEnableToggleStyleConfiguration.State
        let tokens: DesignTokens

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.caption)
                .frame(width: 20, height: 20)
                .foregroundStyle(foregroundStyle(for: state))
                .opacity(opacity(for: state, isPressed: configuration.isPressed))
                .scaleEffect(configuration.isPressed ? 0.9 : 1.0)
                .contentShape(Circle())
                .animation(.easeOut(duration: 0.12), value: state)
                .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
        }

        private func foregroundStyle(
            for state: SliderEnableToggleStyleConfiguration.State
        ) -> AnyShapeStyle {
            switch state {
                case .latent: AnyShapeStyle(.tertiary)
                case .active: AnyShapeStyle(.tint)
                case .bypassed: AnyShapeStyle(.secondary)
            }
        }

        private func opacity(
            for state: SliderEnableToggleStyleConfiguration.State,
            isPressed: Bool
        ) -> Double {
            let base: Double =
                switch state {
                    case .latent: 0.4
                    case .active: 1.0
                    case .bypassed: 0.9
                }
            return isPressed ? base * 0.7 : base
        }
    }
}

#Preview("SliderEnableToggle · three states") {
    PreviewSurface {
        HStack(spacing: 24) {
            DefaultSliderEnableToggleStyle().makeBody(
                configuration: SliderEnableToggleStyleConfiguration(
                    state: .latent, action: {}
                ))
            DefaultSliderEnableToggleStyle().makeBody(
                configuration: SliderEnableToggleStyleConfiguration(
                    state: .active, action: {}
                ))
            DefaultSliderEnableToggleStyle().makeBody(
                configuration: SliderEnableToggleStyleConfiguration(
                    state: .bypassed, action: {}
                ))
        }
        .tint(.orange)
    }
}

#Preview("SliderEnableToggle · dark") {
    PreviewSurface {
        HStack(spacing: 24) {
            DefaultSliderEnableToggleStyle().makeBody(
                configuration: SliderEnableToggleStyleConfiguration(
                    state: .latent, action: {}
                ))
            DefaultSliderEnableToggleStyle().makeBody(
                configuration: SliderEnableToggleStyleConfiguration(
                    state: .active, action: {}
                ))
            DefaultSliderEnableToggleStyle().makeBody(
                configuration: SliderEnableToggleStyleConfiguration(
                    state: .bypassed, action: {}
                ))
        }
        .tint(.orange)
    }
    .preferredColorScheme(.dark)
}
