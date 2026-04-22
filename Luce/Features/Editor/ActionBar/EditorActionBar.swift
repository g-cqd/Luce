import SwiftUI

/// Primary editor action bar. Adapts between compact (single Import menu,
/// promoted Fullscreen button) and regular (separate Photo Library / Open
/// File buttons, Inspector + window-level Fullscreen controls).
///
/// Extracted from `EditorView` in Phase 4a. Receives state values +
/// callbacks as props; no business logic lives here. Chrome (outer layout,
/// padding, label / button / font styling) is delegated to the ambient
/// `EditorActionBarStyle`; the shell owns every visibility guard and
/// keyboard shortcut.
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
    /// `true` while the canvas is displaying the unedited baseline.
    /// Drives the Before/After toggle's active-fill state.
    let isShowingBefore: Bool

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
    let onToggleBeforeAfter: () -> Void
    let onCopyEdits: () -> Void
    let onPasteEdits: () -> Void
    let onReset: () -> Void

    @Environment(\.editorActionBarStyle) private var style

    var body: some View {
        let configuration = EditorActionBarStyleConfiguration(
            isCompact: isCompact,
            hasImage: hasImage,
            leading: AnyView(leadingGroup),
            trailing: AnyView(trailingGroup)
        )
        return AnyView(style.makeBody(configuration: configuration))
    }

    @ViewBuilder
    private var leadingGroup: some View {

        // --- Import ---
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
            // --- History ---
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
    }

    @ViewBuilder
    private var trailingGroup: some View {
        if hasImage {
            // --- Content discovery ---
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

            // --- Before/After toggle ---
            BeforeAfterToggle(
                isShowingBefore: isShowingBefore,
                action: onToggleBeforeAfter
            )

            // --- Fast Preview toggle (RAW only) ---
            if hasRAWData {
                FastPreviewToggle(
                    isActive: isFastPreviewActive,
                    action: onToggleFastPreview
                )
            }

            // --- Primary action ---
            Button { onShowExport() } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .tint(.accentColor)

            // --- Fullscreen (promoted on compact) ---
            if isCompact {
                Button { onToggleFullscreen() } label: {
                    Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .keyboardShortcut("f", modifiers: [.command, .control])
            }

            // --- More menu (all layouts) ---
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

            // --- Window controls (regular only) ---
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
}
