import SwiftUI

// MARK: - Synthetic model factories

extension EditorActionModels {
    /// Build a synthetic `EditorActionModels` for previews.
    ///
    /// Every
    /// callback is a no-op; per-flag knobs are exposed as parameters so
    /// each `#Preview` only declares what it varies.
    fileprivate static func preview(
        isCompact: Bool,
        isRegular: Bool,
        hasImage: Bool,
        canUndo: Bool = true,
        canRedo: Bool = true,
        canPaste: Bool = true,
        hasChanges: Bool = true,
        showCompactLibrary: Bool = false,
        showInspector: Bool = true,
        hasRAW: Bool = false,
        isFastPreviewActive: Bool = false,
        isShowingBefore: Bool = false
    ) -> EditorActionModels {
        EditorActionModels(
            isCompact: isCompact,
            isRegular: isRegular,
            hasImage: hasImage,
            imports: ImportActions(
                isCompact: isCompact,
                onPhotoPicker: {},
                onFileImporter: {}
            ),
            history: HistoryActions(
                canUndo: canUndo,
                canRedo: canRedo,
                isApplying: false,
                onUndo: {},
                onRedo: {}
            ),
            contentDiscovery: ContentDiscoveryActions(
                isCompact: isCompact,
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
                showInspector: showInspector,
                onToggleInspector: {},
                onToggleFullscreen: {}
            ),
            overflow: OverflowMenuActions(
                isCompact: isCompact,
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

// MARK: - Previews

#Preview("Regular — with image") {
    PreviewSurface(.plain) {
        EditorActionBar(
            models: .preview(
                isCompact: false,
                isRegular: true,
                hasImage: true,
                canRedo: false
            )
        )
        .padding()
    }
}

#Preview("Compact — with image") {
    PreviewSurface(.plain) {
        EditorActionBar(
            models: .preview(
                isCompact: true,
                isRegular: false,
                hasImage: true,
                canPaste: false,
                showInspector: false
            )
        )
        .padding()
    }
}

#Preview("Regular — no image") {
    PreviewSurface(.plain) {
        EditorActionBar(
            models: .preview(
                isCompact: false,
                isRegular: true,
                hasImage: false,
                canUndo: false,
                canRedo: false,
                canPaste: false,
                hasChanges: false
            )
        )
        .padding()
    }
}

#Preview("Compact — library open") {
    PreviewSurface(.plain) {
        EditorActionBar(
            models: .preview(
                isCompact: true,
                isRegular: false,
                hasImage: true,
                canUndo: false,
                canRedo: false,
                canPaste: false,
                hasChanges: false,
                showCompactLibrary: true,
                showInspector: false
            )
        )
        .padding()
    }
}
