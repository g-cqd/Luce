import Foundation

/// Single source of truth for translating editor state
/// (`EditorPresenter` + `Router` + `EditorImportCoordinator`) into the
/// typed `EditorActionModels` that both action bars consume.
///
/// Centralising the construction here means the callback wiring
/// ("`router.openExport()`", "`presenter.undo()`", …) lives in exactly
/// one place. Toggle helpers that involve animation / `reduceMotion` /
/// chrome controllers stay in `EditorScreen` and are passed in as
/// closures — the builder is intentionally kept ignorant of the screen's
/// `@Environment` inputs.
enum EditorActionModelBuilder {
    @MainActor
    static func build(
        presenter: EditorPresenter,
        router: Router,
        importCoordinator: EditorImportCoordinator,
        isCompact: Bool,
        isRegular: Bool,
        toggleCompactLibrary: @escaping @MainActor () -> Void,
        toggleFullscreen: @escaping @MainActor () -> Void,
        toggleBeforeAfter: @escaping @MainActor () -> Void
    ) -> EditorActionModels {
        let hasImage = presenter.document.originalImage != nil

        return EditorActionModels(
            isCompact: isCompact,
            isRegular: isRegular,
            hasImage: hasImage,
            imports: ImportActions(
                isCompact: isCompact,
                onPhotoPicker: { importCoordinator.showPhotoPicker = true },
                onFileImporter: { importCoordinator.showFileImporter = true }
            ),
            history: HistoryActions(
                canUndo: presenter.canUndo,
                canRedo: presenter.canRedo,
                isApplying: presenter.isApplyingUndoRedo,
                onUndo: { presenter.undo() },
                onRedo: { presenter.redo() }
            ),
            contentDiscovery: ContentDiscoveryActions(
                isCompact: isCompact,
                showLibrary: router.isCompactLibraryOpen,
                onToggleLibrary: toggleCompactLibrary,
                onShowMetadata: { router.openMetadata() },
                onShowPresets: { router.openPresets() },
                onShowLayers: { router.openLayers() }
            ),
            viewMode: ViewModeActions(
                isShowingBefore: presenter.viewMode == .showingBefore,
                hasRAW: presenter.document.hasRAWData,
                isFastPreviewActive: presenter.document.isShowingEmbeddedPreview,
                onToggleBefore: toggleBeforeAfter,
                onToggleFastPreview: { presenter.toggleFastPreview() }
            ),
            export: ExportActions(onExport: { router.openExport() }),
            windowControls: WindowControlsActions(
                showInspector: router.isInspectorVisible,
                onToggleInspector: { router.toggleInspector() },
                onToggleFullscreen: toggleFullscreen
            ),
            overflow: OverflowMenuActions(
                isCompact: isCompact,
                canPaste: presenter.canPasteEdits,
                hasChanges: presenter.document.parameters.hasChanges,
                canImportXMPSidecar: hasImage,
                showHistogram: presenter.showHistogram,
                onShowMetadata: { router.openMetadata() },
                onShowPresets: { router.openPresets() },
                onShowLayers: { router.openLayers() },
                onShowSettingsGuide: { router.openSettingsGuide() },
                onShowPipelineSettings: { router.openPipelineSettings() },
                onCopy: { presenter.copyCurrentEdits() },
                onPaste: { presenter.pasteCopiedEdits() },
                onImportXMPSidecar: { importCoordinator.showXMPSidecarImporter = true },
                onToggleHistogram: { presenter.showHistogram.toggle() },
                onReset: { presenter.reset() }
            )
        )
    }
}
