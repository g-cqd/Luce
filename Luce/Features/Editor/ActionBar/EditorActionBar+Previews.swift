import SwiftUI

#Preview("Regular — with image") {
    PreviewSurface(.plain) {
        EditorActionBar(
            hasImage: true,
            isCompact: false,
            isRegular: true,
            canUndo: true,
            canRedo: false,
            isApplyingUndoRedo: false,
            canPasteEdits: true,
            hasChanges: true,
            showCompactLibrary: false,
            showInspector: true,
            hasRAWData: false,
            isFastPreviewActive: false,
            isShowingBefore: false,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onUndo: {},
            onRedo: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleInspector: {},
            onToggleFastPreview: {},
            onToggleBeforeAfter: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}

#Preview("Compact — with image") {
    PreviewSurface(.plain) {
        EditorActionBar(
            hasImage: true,
            isCompact: true,
            isRegular: false,
            canUndo: true,
            canRedo: true,
            isApplyingUndoRedo: false,
            canPasteEdits: false,
            hasChanges: true,
            showCompactLibrary: false,
            showInspector: false,
            hasRAWData: false,
            isFastPreviewActive: false,
            isShowingBefore: false,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onUndo: {},
            onRedo: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleInspector: {},
            onToggleFastPreview: {},
            onToggleBeforeAfter: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}

#Preview("Regular — no image") {
    PreviewSurface(.plain) {
        EditorActionBar(
            hasImage: false,
            isCompact: false,
            isRegular: true,
            canUndo: false,
            canRedo: false,
            isApplyingUndoRedo: false,
            canPasteEdits: false,
            hasChanges: false,
            showCompactLibrary: false,
            showInspector: true,
            hasRAWData: false,
            isFastPreviewActive: false,
            isShowingBefore: false,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onUndo: {},
            onRedo: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleInspector: {},
            onToggleFastPreview: {},
            onToggleBeforeAfter: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}

#Preview("Compact — library open") {
    PreviewSurface(.plain) {
        EditorActionBar(
            hasImage: true,
            isCompact: true,
            isRegular: false,
            canUndo: false,
            canRedo: false,
            isApplyingUndoRedo: false,
            canPasteEdits: false,
            hasChanges: false,
            showCompactLibrary: true,
            showInspector: false,
            hasRAWData: false,
            isFastPreviewActive: false,
            isShowingBefore: false,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onUndo: {},
            onRedo: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleInspector: {},
            onToggleFastPreview: {},
            onToggleBeforeAfter: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}
