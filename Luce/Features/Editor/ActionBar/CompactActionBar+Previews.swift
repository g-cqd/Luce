#if DEBUG
    import SwiftUI

    #Preview("Default") {
        PreviewSurface(.plain) {
            CompactActionBar(
                models: .compactPreview(
                    showCompactLibrary: false,
                    hasRAW: true,
                    isFastPreviewActive: true
                )
            )
            .padding()
        }
    }

    #Preview("Library open") {
        PreviewSurface(.plain) {
            CompactActionBar(
                models: .compactPreview(
                    showCompactLibrary: true,
                    canPaste: false,
                    hasChanges: false
                )
            )
            .padding()
        }
    }

    extension EditorActionModels {
        /// Synthetic compact-only model for `CompactActionBar` previews.
        ///
        /// Pinned to `isCompact = true`, `isRegular = false` since the
        /// compact bar is never rendered on regular layouts.
        fileprivate static func compactPreview(
            showCompactLibrary: Bool,
            canPaste: Bool = true,
            hasChanges: Bool = true,
            hasRAW: Bool = false,
            isFastPreviewActive: Bool = false,
            isShowingBefore: Bool = false
        ) -> EditorActionModels {
            EditorActionModels(
                isCompact: true,
                isRegular: false,
                hasImage: true,
                imports: ImportActions(
                    isCompact: true,
                    onPhotoPicker: {},
                    onFileImporter: {}
                ),
                history: HistoryActions(
                    canUndo: false,
                    canRedo: false,
                    isApplying: false,
                    onUndo: {},
                    onRedo: {}
                ),
                contentDiscovery: ContentDiscoveryActions(
                    isCompact: true,
                    showLibrary: showCompactLibrary,
                    onToggleLibrary: {},
                    onShowMetadata: {},
                    onShowPresets: {}
                ),
                viewMode: ViewModeActions(
                    isShowingBefore: isShowingBefore,
                    hasRAW: hasRAW,
                    isFastPreviewActive: isFastPreviewActive,
                    onToggleBefore: {},
                    onToggleFastPreview: {}
                ),
                export: ExportActions(onExport: {}),
                windowControls: WindowControlsActions(
                    showInspector: false,
                    onToggleInspector: {},
                    onToggleFullscreen: {}
                ),
                overflow: OverflowMenuActions(
                    isCompact: true,
                    canPaste: canPaste,
                    hasChanges: hasChanges,
                    canImportXMPSidecar: true,
                    showHistogram: false,
                    onShowMetadata: {},
                    onShowPresets: {},
                    onShowSettingsGuide: {},
                    onShowPipelineSettings: {},
                    onCopy: {},
                    onPaste: {},
                    onImportXMPSidecar: {},
                    onToggleHistogram: {},
                    onReset: {}
                )
            )
        }
    }
#endif
