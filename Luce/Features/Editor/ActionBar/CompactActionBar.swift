import SwiftUI

/// Compact bar shown at the drawer's minimum detent — quick actions only.
///
/// Extracted from `EditorView` in Phase 4a. Always runs in a compact layout
/// context, so unlike `EditorActionBar` it has no size-class branching.
struct CompactActionBar: View {

    let showCompactLibrary: Bool
    let canPasteEdits: Bool
    let hasChanges: Bool
    let hasRAWData: Bool
    let isFastPreviewActive: Bool
    let isShowingBefore: Bool

    let onShowPhotoPicker: () -> Void
    let onShowFileImporter: () -> Void
    let onToggleCompactLibrary: () -> Void
    let onShowMetadata: () -> Void
    let onShowPresets: () -> Void
    let onShowSettingsGuide: () -> Void
    let onShowExport: () -> Void
    let onToggleFullscreen: () -> Void
    let onToggleFastPreview: () -> Void
    let onToggleBeforeAfter: () -> Void
    let onCopyEdits: () -> Void
    let onPasteEdits: () -> Void
    let onReset: () -> Void

    var body: some View {
        HStack(spacing: 16) {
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

            Spacer()

            Button { onToggleCompactLibrary() } label: {
                Label(
                    showCompactLibrary ? "Hide Library" : "Show Library",
                    systemImage: showCompactLibrary ? "xmark" : "photo.stack"
                )
                .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(showCompactLibrary ? "Hide Library" : "Show Library")

            Button { onShowMetadata() } label: {
                Label("Photo Info", systemImage: "info.circle")
            }

            Button { onShowPresets() } label: {
                Label("Presets", systemImage: "square.stack")
            }

            BeforeAfterToggle(
                isShowingBefore: isShowingBefore,
                action: onToggleBeforeAfter
            )

            if hasRAWData {
                FastPreviewToggle(
                    isActive: isFastPreviewActive,
                    action: onToggleFastPreview
                )
            }

            Button { onShowExport() } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .tint(.accentColor)

            Button { onToggleFullscreen() } label: {
                Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
            }

            MoreMenu(
                isCompact: true,
                canPasteEdits: canPasteEdits,
                hasChanges: hasChanges,
                onShowMetadata: onShowMetadata,
                onShowPresets: onShowPresets,
                onShowSettingsGuide: onShowSettingsGuide,
                onCopyEdits: onCopyEdits,
                onPasteEdits: onPasteEdits,
                onReset: onReset
            )
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, 16)
    }
}
