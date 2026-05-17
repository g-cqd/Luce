import SwiftUI

/// Stack of `CapabilityRow`s for a set of presentations, preserving the
/// order supplied by the caller.
struct CapabilityList: View {
    let presentations: [PhotoCapabilityPresentation]

    var body: some View {
        ForEach(presentations) { presentation in
            CapabilityRow(presentation: presentation)
        }
    }
}

/// Single capability entry.
///
/// All visual chrome (glyph, typography,
/// availability affordance, arrangement) is delegated to the ambient
/// `CapabilityRowStyle`.
///
/// Declared internal because `PhotoCapabilityPresentation` — the model it
/// surfaces — is internal to the `Luce` app target. Widen both if this ever
/// needs to cross a module boundary.
struct CapabilityRow: View {
    let presentation: PhotoCapabilityPresentation

    @Environment(\.capabilityRowStyle) private var style

    init(presentation: PhotoCapabilityPresentation) {
        self.presentation = presentation
    }

    var body: some View {
        let configuration = CapabilityRowStyleConfiguration(
            title: presentation.title,
            detail: presentation.detail,
            isAvailable: presentation.isAvailable
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
