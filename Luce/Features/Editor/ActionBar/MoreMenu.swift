import SwiftUI

/// Overflow menu for secondary actions on all layouts.
///
/// Extracted from `EditorView` in Phase 4a. Owns the reset-confirmation
/// dialog state locally so the confirmation sheet stays attached to the
/// Menu that triggers it.
struct MoreMenu: View {

    /// When `true`, the compact-only Photo Info / Presets items render at
    /// the top of the menu. On regular layouts these actions have their
    /// own toolbar buttons, so the menu stays short.
    let isCompact: Bool
    let canPasteEdits: Bool
    let hasChanges: Bool

    let onShowMetadata: () -> Void
    let onShowPresets: () -> Void
    let onShowSettingsGuide: () -> Void
    let onCopyEdits: () -> Void
    let onPasteEdits: () -> Void
    let onReset: () -> Void

    @Environment(\.haptics) private var haptics
    @Environment(\.moreMenuStyle) private var style

    @State private var showResetConfirmation = false

    var body: some View {
        Menu {
            if isCompact {
                Button { onShowMetadata() } label: {
                    Label("Photo Info", systemImage: "info.circle")
                }

                Button { onShowPresets() } label: {
                    Label("Presets", systemImage: "square.stack")
                }

                Divider()
            }

            Button { onCopyEdits() } label: {
                Label("Copy Edits", systemImage: "doc.on.doc")
            }
            .keyboardShortcut("c", modifiers: .command)

            Button { onPasteEdits() } label: {
                Label("Paste Edits", systemImage: "doc.on.clipboard")
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(!canPasteEdits)

            Divider()

            Button { onShowSettingsGuide() } label: {
                Label("Settings Guide", systemImage: "book")
            }

            Divider()

            Button(role: .destructive) {
                showResetConfirmation = true
            } label: {
                Label("Reset All Edits", systemImage: "arrow.counterclockwise")
            }
            .disabled(!hasChanges)
        } label: {
            AnyView(
                style.makeBody(
                    configuration: MoreMenuStyleConfiguration(
                        title: "More",
                        systemImage: "ellipsis.circle"
                    )
                )
            )
        }
        .confirmationDialog(
            "Reset All Edits",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) {
                haptics.warning()
                onReset()
            }
        }
    }
}
