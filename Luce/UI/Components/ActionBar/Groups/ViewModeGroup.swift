import SwiftUI

/// Before/After toggle plus the RAW-only Fast Preview toggle.
///
/// `BeforeAfterToggle` and `FastPreviewToggle` are existing atomic
/// toggle components; this group composes them and gates Fast Preview
/// on `hasRAW`. Visibility of the entire group is the caller's
/// responsibility (typically guarded on `hasImage`).
struct ViewModeGroup: View {

    let actions: ViewModeActions

    var body: some View {
        BeforeAfterToggle(
            isShowingBefore: actions.isShowingBefore,
            action: actions.onToggleBefore
        )

        if actions.hasRAW {
            FastPreviewToggle(
                isActive: actions.isFastPreviewActive,
                action: actions.onToggleFastPreview
            )
        }
    }
}
