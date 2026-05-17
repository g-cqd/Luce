import SwiftUI

/// Toolbar toggle that flips the canvas between the user's edited.
///
/// result and the unedited baseline. Provides a persistent,
/// discoverable complement to the canvas long-press-to-peek gesture
/// — the same `EditorViewMode` state, driven either way.
///
/// The shell is a thin semantic surface — two inputs
/// (`isShowingBefore`, `action`) — and delegates the entire visual
/// (glyph, pill background, press feedback, accessibility metadata)
/// to the ambient `BeforeAfterToggleStyle`.
/// `DefaultBeforeAfterToggleStyle` matches `FastPreviewToggle`'s
/// dimensions so the two toolbar toggles read as a set.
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
