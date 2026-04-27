import SwiftUI

/// Primary "Export" button with its accent tint and ⌘⇧E shortcut.
struct ExportGroup: View {

    let actions: ExportActions

    var body: some View {
        Button {
            actions.onExport()
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .keyboardShortcut("e", modifiers: [.command, .shift])
        .tint(.accentColor)
    }
}
