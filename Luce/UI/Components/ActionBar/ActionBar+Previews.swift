#if DEBUG
    import SwiftUI

    // MARK: - Synthetic action models for previews

    extension ImportActions {
        fileprivate static let preview = ImportActions(
            isCompact: false,
            onPhotoPicker: {},
            onFileImporter: {}
        )
        fileprivate static let previewCompact = ImportActions(
            isCompact: true,
            onPhotoPicker: {},
            onFileImporter: {}
        )
    }

    extension HistoryActions {
        fileprivate static let preview = HistoryActions(
            canUndo: true,
            canRedo: true,
            isApplying: false,
            onUndo: {},
            onRedo: {}
        )
        fileprivate static let previewDisabled = HistoryActions(
            canUndo: false,
            canRedo: false,
            isApplying: false,
            onUndo: {},
            onRedo: {}
        )
    }

    extension ContentDiscoveryActions {
        fileprivate static let preview = ContentDiscoveryActions(
            isCompact: false,
            showLibrary: false,
            onToggleLibrary: {},
            onShowMetadata: {},
            onShowPresets: {}
        )
        fileprivate static let previewCompactClosed = ContentDiscoveryActions(
            isCompact: true,
            showLibrary: false,
            onToggleLibrary: {},
            onShowMetadata: {},
            onShowPresets: {}
        )
        fileprivate static let previewCompactOpen = ContentDiscoveryActions(
            isCompact: true,
            showLibrary: true,
            onToggleLibrary: {},
            onShowMetadata: {},
            onShowPresets: {}
        )
    }

    extension ViewModeActions {
        fileprivate static let preview = ViewModeActions(
            isShowingBefore: false,
            hasRAW: false,
            isFastPreviewActive: false,
            onToggleBefore: {},
            onToggleFastPreview: {}
        )
        fileprivate static let previewRAW = ViewModeActions(
            isShowingBefore: false,
            hasRAW: true,
            isFastPreviewActive: false,
            onToggleBefore: {},
            onToggleFastPreview: {}
        )
    }

    extension ExportActions {
        fileprivate static let preview = ExportActions(onExport: {})
    }

    extension WindowControlsActions {
        fileprivate static let preview = WindowControlsActions(
            showInspector: true,
            onToggleInspector: {},
            onToggleFullscreen: {}
        )
    }

    extension OverflowMenuActions {
        fileprivate static let preview = OverflowMenuActions(
            isCompact: false,
            canPaste: true,
            hasChanges: true,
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
        fileprivate static let previewCompact = OverflowMenuActions(
            isCompact: true,
            canPaste: true,
            hasChanges: true,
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
    }

    // MARK: - Group atom previews

    #Preview("ImportGroup — regular") {
        PreviewSurface(.plain) {
            HStack { ImportGroup(actions: .preview) }
        }
    }

    #Preview("ImportGroup — compact") {
        PreviewSurface(.plain) {
            HStack { ImportGroup(actions: .previewCompact) }
        }
    }

    #Preview("HistoryGroup — enabled") {
        PreviewSurface(.plain) {
            HStack { HistoryGroup(actions: .preview) }
        }
    }

    #Preview("HistoryGroup — disabled") {
        PreviewSurface(.plain) {
            HStack { HistoryGroup(actions: .previewDisabled) }
        }
    }

    #Preview("ContentDiscoveryGroup — regular") {
        PreviewSurface(.plain) {
            HStack { ContentDiscoveryGroup(actions: .preview) }
        }
    }

    #Preview("ContentDiscoveryGroup — compact closed") {
        PreviewSurface(.plain) {
            HStack { ContentDiscoveryGroup(actions: .previewCompactClosed) }
        }
    }

    #Preview("ContentDiscoveryGroup — compact open") {
        PreviewSurface(.plain) {
            HStack { ContentDiscoveryGroup(actions: .previewCompactOpen) }
        }
    }

    #Preview("ViewModeGroup — non-RAW") {
        PreviewSurface(.plain) {
            HStack { ViewModeGroup(actions: .preview) }
        }
    }

    #Preview("ViewModeGroup — RAW") {
        PreviewSurface(.plain) {
            HStack { ViewModeGroup(actions: .previewRAW) }
        }
    }

    #Preview("ExportGroup") {
        PreviewSurface(.plain) {
            HStack { ExportGroup(actions: .preview) }
        }
    }

    #Preview("WindowControlsGroup") {
        PreviewSurface(.plain) {
            HStack { WindowControlsGroup(actions: .preview) }
        }
    }

    #Preview("CompactFullscreenGroup") {
        PreviewSurface(.plain) {
            HStack { CompactFullscreenGroup(onToggleFullscreen: {}) }
        }
    }

    #Preview("OverflowMenuGroup — regular") {
        PreviewSurface(.plain) {
            HStack { OverflowMenuGroup(actions: .preview) }
        }
    }

    #Preview("OverflowMenuGroup — compact") {
        PreviewSurface(.plain) {
            HStack { OverflowMenuGroup(actions: .previewCompact) }
        }
    }

    // MARK: - Composed shell previews

    #Preview("ActionBar — empty (no image)") {
        PreviewSurface(.canvas) {
            ActionBar(
                isCompact: false,
                hasImage: false,
                leading: { ImportGroup(actions: .preview) },
                trailing: { EmptyView() }
            )
        }
    }

    #Preview("ActionBar — full editor (regular, image loaded)") {
        PreviewSurface(.canvas) {
            ActionBar(
                isCompact: false,
                hasImage: true,
                leading: {
                    ImportGroup(actions: .preview)
                    Spacer().frame(width: 8)
                    HistoryGroup(actions: .preview)
                },
                trailing: {
                    ContentDiscoveryGroup(actions: .preview)
                    Spacer().frame(width: 8)
                    ViewModeGroup(actions: .previewRAW)
                    ExportGroup(actions: .preview)
                    OverflowMenuGroup(actions: .preview)
                    WindowControlsGroup(actions: .preview)
                }
            )
        }
    }

    #Preview("ActionBar — compact (image loaded, RAW)") {
        PreviewSurface(.canvas) {
            ActionBar(
                isCompact: true,
                hasImage: true,
                leading: {
                    ImportGroup(actions: .previewCompact)
                    Spacer().frame(width: 4)
                    HistoryGroup(actions: .preview)
                },
                trailing: {
                    ContentDiscoveryGroup(actions: .previewCompactClosed)
                    ViewModeGroup(actions: .previewRAW)
                    ExportGroup(actions: .preview)
                    CompactFullscreenGroup(onToggleFullscreen: {})
                    OverflowMenuGroup(actions: .previewCompact)
                }
            )
        }
    }

    // MARK: - Off-editor reusability proof

    /// Demonstrates that the atomic shell + group atoms can be composed on a
    /// non-editor screen with synthetic models — no `EditorPresenter`, no
    /// `Router` instance required. Future hosts (preset library, share
    /// extension preview, future viewer) follow this recipe.
    #Preview("ActionBar — off-editor host (synthetic only)") {
        PreviewSurface(.plain) {
            ActionBar(
                isCompact: false,
                hasImage: true,
                leading: {
                    ImportGroup(actions: .preview)
                },
                trailing: {
                    ExportGroup(actions: .preview)
                    OverflowMenuGroup(actions: .preview)
                }
            )
        }
    }
#endif
