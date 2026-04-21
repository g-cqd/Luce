import SwiftUI

/// Toolbar toggle that switches the editor preview between the camera's
/// embedded JPEG thumbnail (active state) and a real `CIRAWFilter` decode
/// of the raw sensor data (inactive state).
///
/// Unlike the rest of the action bar — which uses borderless icon buttons —
/// this control renders a filled pill behind the icon when `isActive` is
/// true. The asymmetric treatment is deliberate: the user explicitly asked
/// for a control whose visual state makes it obvious whether the "fast"
/// (already-processed camera preview) path is currently in effect.
///
/// Tapping flips the state via `action`. The action is passed as a closure
/// so the bar doesn't need to know about the presenter that owns the
/// actual swap logic.
struct FastPreviewToggle: View {

    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(
                isActive ? "Showing Fast Preview" : "Showing RAW Decode",
                systemImage: "sparkles"
            )
        }
        .buttonStyle(FastPreviewToggleStyle(isActive: isActive))
        .accessibilityLabel("Fast Preview")
        .accessibilityValue(isActive ? "On" : "Off")
        .accessibilityHint(isActive
            ? "Tap to decode the raw sensor data instead of the camera's embedded preview"
            : "Tap to switch back to the camera's embedded preview")
    }
}

/// Custom `ButtonStyle` that fills the background with `.tint` opacity when
/// active and draws nothing when inactive — matching the surrounding
/// borderless icon buttons in the bar.
private struct FastPreviewToggleStyle: ButtonStyle {

    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(minWidth: 28, minHeight: 28)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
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

#Preview("Active") {
    FastPreviewToggle(isActive: true, action: {})
        .padding()
}

#Preview("Inactive") {
    FastPreviewToggle(isActive: false, action: {})
        .padding()
}
