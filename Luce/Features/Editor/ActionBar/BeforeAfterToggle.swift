import SwiftUI

/// Toolbar toggle that flips the canvas between the edited result and
/// the unedited baseline — a persistent, discoverable complement to
/// the canvas's long-press-to-peek gesture. Both drive the same
/// `EditorViewMode`. Visual chrome is delegated to the ambient
/// `BeforeAfterToggleStyle`, whose default sizes match
/// `FastPreviewToggle` so the two read as a set.
struct BeforeAfterToggle: View {
    let isShowingBefore: Bool
    let action: () -> Void

    @Environment(\.beforeAfterToggleStyle) private var style

    var body: some View {
        let configuration = BeforeAfterToggleStyleConfiguration(
            isShowingBefore: isShowingBefore,
            action: action
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}

#Preview("Showing edits") {
    BeforeAfterToggle(isShowingBefore: false, action: {})
        .padding()
}

#Preview("Showing original") {
    BeforeAfterToggle(isShowingBefore: true, action: {})
        .padding()
}
