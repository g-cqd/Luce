import SwiftUI

/// Photo Library / Open File controls.
///
/// On compact size class, both choices collapse into a single `Menu`
/// labelled "Import". On regular size class, two side-by-side buttons
/// surface each entry point. The ⌘O shortcut fires "Open File" in both
/// modes; it lives on a hidden zero-size view so it stays active even
/// when the visible button is the menu wrapper (which can't carry the
/// shortcut on its parent button).
struct ImportGroup: View {

    let actions: ImportActions

    var body: some View {
        if actions.isCompact {
            Menu {
                Button {
                    actions.onPhotoPicker()
                } label: {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }
                Button {
                    actions.onFileImporter()
                } label: {
                    Label("Open File", systemImage: "folder")
                }
            } label: {
                Label("Import", systemImage: "photo.badge.plus")
            }
        } else {
            Button {
                actions.onPhotoPicker()
            } label: {
                Label("Photo Library", systemImage: "photo.on.rectangle")
            }

            Button {
                actions.onFileImporter()
            } label: {
                Label("Open File", systemImage: "folder")
            }
        }

        // ⌘O always opens the file importer, even in compact mode where
        // the visible affordance is the Menu (which can't host its own
        // shortcut).
        Color.clear.frame(width: 0, height: 0)
            .keyboardShortcut("o", modifiers: .command)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
