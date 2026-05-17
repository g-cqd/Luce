import SwiftUI

/// Compact toggle displayed next to a `ValueSlider` that bypasses a
/// single adjustment parameter without losing its value. The three
/// display states — `latent`, `active`, `bypassed` — map onto the
/// combined `(isInteractive, isEnabled)` inputs:
///
/// | `isInteractive` | `isEnabled` | state     | Meaning                        |
/// |-----------------|-------------|-----------|--------------------------------|
/// | `false`         | —           | `.latent` | Slider at baseline — nothing   |
/// |                 |             |           | to bypass; toggle is dimmed.   |
/// | `true`          | `true`      | `.active` | Parameter is on; tap bypasses. |
/// | `true`          | `false`     | `.bypassed` | Parameter is suppressed; tap reactivates. |
///
/// Tapping the control in the two interactive states flips the bit via
/// the `isEnabled` binding; in the latent state the action is a no-op.
/// Everything visual (dimming, filled vs outlined glyph, tint, size) is
/// delegated to `SliderEnableToggleStyle` so the worksheet-driven
/// designer workflow stays intact.
struct SliderEnableToggle: View {
    @Binding var isEnabled: Bool
    /// `true` when the associated slider has been moved away from its.
    ///
    /// baseline. When `false` the toggle is latent — visually present
    /// but non-interactive, because there's nothing yet to bypass.
    let isInteractive: Bool

    @Environment(\.sliderEnableToggleStyle) private var style

    var body: some View {
        let state: SliderEnableToggleStyleConfiguration.State = {
            guard isInteractive else { return .latent }
            return isEnabled ? .active : .bypassed
        }()
        let configuration = SliderEnableToggleStyleConfiguration(
            state: state,
            action: {
                guard isInteractive else { return }
                isEnabled.toggle()
            }
        )
        // VoiceOver label set on the shell because the default style is
        // an icon-only Button. HIG `accessibility`: "custom buttons …
        // should be operable with VoiceOver and convey the same
        // information as controls using standard API equivalents."
        let label: String = {
            switch state {
                case .latent: "Bypass — unavailable at baseline"
                case .active: "Bypass parameter"
                case .bypassed: "Reactivate parameter"
            }
        }()
        return style.makeBody(configuration: configuration)
            .accessibilityLabel(label)
            .accessibilityHint("Double tap to toggle whether this adjustment affects the photo.")
    }
}

#Preview("SliderEnableToggle · three states") {
    VStack(alignment: .leading, spacing: 12) {
        HStack {
            Text("Latent").font(.caption).foregroundStyle(.secondary)
            Spacer()
            SliderEnableToggle(isEnabled: .constant(true), isInteractive: false)
        }
        HStack {
            Text("Active").font(.caption).foregroundStyle(.secondary)
            Spacer()
            SliderEnableToggle(isEnabled: .constant(true), isInteractive: true)
        }
        HStack {
            Text("Bypassed").font(.caption).foregroundStyle(.secondary)
            Spacer()
            SliderEnableToggle(isEnabled: .constant(false), isInteractive: true)
        }
    }
    .padding()
    .tint(.orange)
}
