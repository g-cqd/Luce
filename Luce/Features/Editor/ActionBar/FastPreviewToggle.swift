import SwiftUI

/// Toolbar toggle that switches the editor preview between the
/// camera's embedded JPEG thumbnail (active) and a real `CIRAWFilter`
/// decode of the raw sensor data (inactive). All visual chrome is
/// delegated to the ambient `FastPreviewToggleStyle`.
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
