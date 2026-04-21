import SwiftUI

/// Toolbar toggle that switches the editor preview between the camera's
/// embedded JPEG thumbnail (active state) and a real `CIRAWFilter` decode
/// of the raw sensor data (inactive state).
///
/// The shell is a thin semantic surface — two inputs (`isActive`, `action`)
/// — and delegates the entire visual (icon, pill background, press
/// feedback, accessibility metadata) to the ambient `FastPreviewToggleStyle`.
/// `DefaultFastPreviewToggleStyle` reproduces the pre-refactor
/// filled-on-active affordance verbatim; designers can swap to a labeled
/// pill, a bordered toggle, or any other shape without touching call sites.
struct FastPreviewToggle: View {

    let isActive: Bool
    let action: () -> Void

    @Environment(\.fastPreviewToggleStyle) private var style

    var body: some View {
        let configuration = FastPreviewToggleStyleConfiguration(
            isActive: isActive,
            action: action
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}

#Preview("Active") {
    FastPreviewToggle(isActive: true, action: {})
        .padding()
}

#Preview("Inactive") {
    FastPreviewToggle(isActive: false, action: {})
        .padding()
}
