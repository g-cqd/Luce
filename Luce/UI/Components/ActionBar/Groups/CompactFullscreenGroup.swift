import SwiftUI

/// Promoted Fullscreen button rendered only on compact layouts.
///
/// On regular layouts, Fullscreen lives inside `WindowControlsGroup`
/// next to the Inspector toggle. On compact, the Inspector toggle is
/// hidden entirely (no inspector pane) and Fullscreen gets promoted to
/// the trailing strip beside Export. This atom carries the same
/// ⌘⌃F shortcut as the regular variant.
struct CompactFullscreenGroup: View {

    let onToggleFullscreen: () -> Void

    var body: some View {
        Button {
            onToggleFullscreen()
        } label: {
            Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
        }
        .keyboardShortcut("f", modifiers: [.command, .control])
    }
}
