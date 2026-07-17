import SwiftUI

/// Slot for a designer-authored `SliderEnableToggle` variant.
///
/// Copy `makeBody` from `DefaultSliderEnableToggleStyle` as a starting
/// point, then diverge — swap circles for a tiny power glyph, try a
/// chip with the parameter's abbreviated name, or drop tint entirely
/// in favor of stroke weight. Pull scale values from `\.designTokens`
/// so a theme swap still propagates.
///
/// # USER: craft your design here

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomSliderEnableToggleStyle: SliderEnableToggleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here. Reference `configuration.state`
            // and pull dimension / color values from `tokens` — never
            // inline literals.
            Button(action: configuration.action) {
                Image(systemName: symbolName(for: configuration.state))
                    .font(.caption)
            }
            .foregroundStyle(.tint)
            .opacity(configuration.state == .latent ? 0.4 : 1.0)
        }

        private func symbolName(for state: Configuration.State) -> String {
            switch state {
                case .latent: "power"
                case .active: "checkmark"
                case .bypassed: "slash.circle"
            }
        }
    }

    // MARK: - Previews

    private struct _UserCustomSliderEnableTogglePreviewHost: View {
        var body: some View {
            HStack(spacing: 24) {
                UserCustomSliderEnableToggleStyle().makeBody(
                    configuration: SliderEnableToggleStyleConfiguration(
                        state: .latent, action: {}
                    ))
                UserCustomSliderEnableToggleStyle().makeBody(
                    configuration: SliderEnableToggleStyleConfiguration(
                        state: .active, action: {}
                    ))
                UserCustomSliderEnableToggleStyle().makeBody(
                    configuration: SliderEnableToggleStyleConfiguration(
                        state: .bypassed, action: {}
                    ))
            }
            .tint(.orange)
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface {
            _UserCustomSliderEnableTogglePreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            _UserCustomSliderEnableTogglePreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
