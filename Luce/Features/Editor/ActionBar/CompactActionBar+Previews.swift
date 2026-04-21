import SwiftUI

#Preview("Default") {
    PreviewSurface(.plain) {
        CompactActionBar(
            showCompactLibrary: false,
            canPasteEdits: true,
            hasChanges: true,
            hasRAWData: true,
            isFastPreviewActive: true,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleFastPreview: {},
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
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowSettingsGuide: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onToggleFastPreview: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}
