import SwiftUI

/// Undo / Redo button pair with their standard keyboard shortcuts.
///
/// Both buttons disable while an undo/redo is in flight to avoid
/// re-entrant invocation against a recomposing engine. The group
/// renders unconditionally — visibility (e.g. only when `hasImage`)
/// is the caller's responsibility.
struct HistoryGroup: View {

    let actions: HistoryActions

    var body: some View {
        Button {
            actions.onUndo()
        } label: {
            Label("Undo", systemImage: "arrow.uturn.backward")
        }
        .keyboardShortcut("z", modifiers: .command)
        .disabled(!actions.canUndo || actions.isApplying)

        Button {
            actions.onRedo()
        } label: {
            Label("Redo", systemImage: "arrow.uturn.forward")
        }
        .keyboardShortcut("z", modifiers: [.command, .shift])
        .disabled(!actions.canRedo || actions.isApplying)
    }
}
