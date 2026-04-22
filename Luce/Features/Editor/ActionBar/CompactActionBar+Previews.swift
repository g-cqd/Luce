import SwiftUI

#Preview("Default") {
    PreviewSurface(.plain) {
        CompactActionBar(
            showCompactLibrary: false,
            canPasteEdits: true,
            hasChanges: true,
            hasRAWData: true,
            isFastPreviewActive: true,
            isShowingBefore: false,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleFastPreview: {},
            onToggleBeforeAfter: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}

#Preview("Library open") {
    PreviewSurface(.plain) {
        CompactActionBar(
            showCompactLibrary: true,
            canPasteEdits: false,
            hasChanges: false,
            hasRAWData: false,
            isFastPreviewActive: false,
            isShowingBefore: false,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleFastPreview: {},
            onToggleBeforeAfter: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}
