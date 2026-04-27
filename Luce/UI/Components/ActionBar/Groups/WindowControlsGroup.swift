import SwiftUI

/// Window-level chrome: Inspector toggle + Fullscreen toggle.
///
/// Rendered only on regular layouts. The Inspector button's
/// accessibility label flips with `showInspector` so VoiceOver users
/// hear the next action ("Hide Inspector" while open). The compact
/// promoted Fullscreen button lives in `CompactFullscreenGroup`.
struct WindowControlsGroup: View {

    let actions: WindowControlsActions

    var body: some View {
        Button {
            actions.onToggleInspector()
        } label: {
            Label("Toggle Inspector", systemImage: "sidebar.trailing")
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        .accessibilityLabel(actions.showInspector ? "Hide Inspector" : "Show Inspector")

        Button {
            actions.onToggleFullscreen()
        } label: {
            Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
        }
        .keyboardShortcut("f", modifiers: [.command, .control])
    }
}
