import SwiftUI

/// Primary editor action bar. Adapts between compact (single Import menu,
/// promoted Fullscreen button) and regular (separate Photo Library / Open
/// File buttons, Inspector + window-level Fullscreen controls).
///
/// Extracted from `EditorView` in Phase 4a. Receives state values +
/// callbacks as props; no business logic lives here.
struct EditorActionBar: View {

    let hasImage: Bool
    let isCompact: Bool
    /// `true` when horizontal size class is `.regular` **or** `nil`.
    /// Matches the old `hSizeClass == .regular || hSizeClass == nil` guard.
    let isRegular: Bool
    let canUndo: Bool
    let canRedo: Bool
    let isApplyingUndoRedo: Bool
    let canPasteEdits: Bool
    let hasChanges: Bool
    let showCompactLibrary: Bool
    let showInspector: Bool
    /// `true` when the current document has raw sensor data (RAW/ProRAW).
    /// Gates the Fast Preview toggle's visibility.
    let hasRAWData: Bool
    /// `true` while the preview is the camera-supplied embedded JPEG.
    /// Drives the Fast Preview toggle's active-fill state.
    let isFastPreviewActive: Bool

    let onShowPhotoPicker: () -> Void
    let onShowFileImporter: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onToggleCompactLibrary: () -> Void
    let onShowMetadata: () -> Void
    let onShowPresets: () -> Void
    let onShowSettingsGuide: () -> Void
    let onShowExport: () -> Void
    let onToggleFullscreen: () -> Void
    let onToggleInspector: () -> Void
    let onToggleFastPreview: () -> Void
    let onCopyEdits: () -> Void
    let onPasteEdits: () -> Void
    let onReset: () -> Void

    var body: some View {
        HStack(spacing: isCompact ? 12 : 16) {

            // --- Leading group: Import ---
            if isCompact {
                Menu {
                    Button { onShowPhotoPicker() } label: {
                        Label("Photo Library", systemImage: "photo.on.rectangle")
                    }
                    Button { onShowFileImporter() } label: {
                        Label("Open File", systemImage: "folder")
                    }
                } label: {
                    Label("Import", systemImage: "photo.badge.plus")
                }
            } else {
                Button { onShowPhotoPicker() } label: {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }

                Button { onShowFileImporter() } label: {
                    Label("Open File", systemImage: "folder")
                }
            }

            // Open File keyboard shortcut (always active)
            Color.clear.frame(width: 0, height: 0)
                .keyboardShortcut("o", modifiers: .command)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if hasImage {
                // --- Leading group: History ---
                Spacer().frame(width: isCompact ? 4 : 8)

                Button { onUndo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!canUndo || isApplyingUndoRedo)

                Button { onRedo() } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!canRedo || isApplyingUndoRedo)
            }

            Spacer()

            if hasImage {
                // --- Trailing group: Content discovery ---
                if isCompact {
                    Button { onToggleCompactLibrary() } label: {
                        Label(
                            showCompactLibrary ? "Hide Library" : "Show Library",
                            systemImage: showCompactLibrary ? "xmark" : "photo.stack"
                        )
                        .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(showCompactLibrary ? "Hide Library" : "Show Library")
                } else {
                    Button { onShowMetadata() } label: {
                        Label("Photo Info", systemImage: "info.circle")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .shift])

                    Button { onShowPresets() } label: {
                        Label("Presets", systemImage: "square.stack")
                    }

                    Spacer().frame(width: 8)
                }

                // --- Trailing group: Fast Preview toggle (RAW only) ---
                if hasRAWData {
                    FastPreviewToggle(
                        isActive: isFastPreviewActive,
                        action: onToggleFastPreview
                    )
                }

                // --- Trailing group: Primary action ---
                Button { onShowExport() } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .tint(.accentColor)

                // --- Trailing group: Fullscreen (promoted on compact) ---
                if isCompact {
                    Button { onToggleFullscreen() } label: {
                        Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .keyboardShortcut("f", modifiers: [.command, .control])
                }

                // --- Trailing group: More menu (all layouts) ---
                MoreMenu(
                    isCompact: isCompact,
                    canPasteEdits: canPasteEdits,
                    hasChanges: hasChanges,
                    onShowMetadata: onShowMetadata,
                    onShowPresets: onShowPresets,
                    onShowSettingsGuide: onShowSettingsGuide,
                    onCopyEdits: onCopyEdits,
                    onPasteEdits: onPasteEdits,
                    onReset: onReset
                )

                // --- Trailing group: Window controls (regular only) ---
                if isRegular {
                    Button { onToggleInspector() } label: {
                        Label("Toggle Inspector", systemImage: "sidebar.trailing")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .accessibilityLabel(showInspector ? "Hide Inspector" : "Show Inspector")

                    Button { onToggleFullscreen() } label: {
                        Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .keyboardShortcut("f", modifiers: [.command, .control])
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}
