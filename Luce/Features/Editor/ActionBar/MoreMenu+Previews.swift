import SwiftUI

#Preview("Compact") {
    PreviewSurface(.plain) {
        MoreMenu(
            isCompact: true,
            canPasteEdits: true,
            hasChanges: true,
            onShowMetadata: {},
            onShowPresets: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}

#Preview("Regular") {
    PreviewSurface(.plain) {
        MoreMenu(
            isCompact: false,
            canPasteEdits: false,
            hasChanges: false,
            onShowMetadata: {},
            onShowPresets: {},
            onCopyEdits: {},
            onPasteEdits: {},
            onReset: {}
        )
        .padding()
    }
}
