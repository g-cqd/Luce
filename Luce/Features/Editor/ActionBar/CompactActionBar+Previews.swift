import SwiftUI

#Preview("Default") {
    PreviewSurface(.plain) {
        CompactActionBar(
            showCompactLibrary: false,
            canPasteEdits: true,
            hasChanges: true,
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowExport: {},
            onToggleFullscreen: {},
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
            onShowPhotoPicker: {},
            onShowFileImporter: {},
            onToggleCompactLibrary: {},
            onShowMetadata: {},
            onShowPresets: {},
            onShowExport: {},
            onToggleFullscreen: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}
