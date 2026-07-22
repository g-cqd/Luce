import SwiftUI

/// Library / Photo Info / Presets entry points.
///
/// On compact size class, the group renders a single Library drawer
/// toggle; the symbol replace transition (`photo.stack` ⇄ `xmark`)
/// signals open/closed state. Photo Info + Presets are folded into
/// `OverflowMenuGroup` on compact.
///
/// On regular size class, the toggle is replaced by two side-by-side
/// buttons (Photo Info, Presets). Photo Info owns the ⌘⇧I shortcut.
struct ContentDiscoveryGroup: View {
    let actions: ContentDiscoveryActions

    var body: some View {
        if actions.isCompact {
            Button {
                actions.onToggleLibrary()
            } label: {
                Label(
                    actions.showLibrary ? "Hide Library" : "Show Library",
                    systemImage: actions.showLibrary ? "xmark" : "photo.stack"
                )
                .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(actions.showLibrary ? "Hide Library" : "Show Library")
        } else {
            Button {
                actions.onShowMetadata()
            } label: {
                Label("Photo Info", systemImage: "info.circle")
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])

            Button {
                actions.onShowLayers()
            } label: {
                Label("Layers", systemImage: "square.3.layers.3d")
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])

            Button {
                actions.onShowPresets()
            } label: {
                Label("Presets", systemImage: "slider.horizontal.below.square.filled.and.square")
            }
        }
    }
}
