import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// Consistent background and insets for previews of primitives and components.
///
/// Wrap the preview body in `PreviewSurface { ... }` so every preview renders
/// against the same backdrop, making visual differences attributable to the
/// component under test rather than to the host container. The default surface
/// matches the editor's black canvas; pass `.form` when previewing list / form
/// rows that expect a system-grouped background.
struct PreviewSurface<Content: View>: View {

    enum Style {
        /// Editor canvas (black).
        case canvas
        /// Grouped list / form background.
        case form
        /// Plain system background.
        case plain
    }

    let style: Style
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(
        _ style: Style = .canvas, padding: CGFloat = 16,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.style = style
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(backgroundColor)
            // Bound the accessibility tree at the preview root.
            //
            // PreviewShell's AX background fetch (`AXRemoteElement-BackgroundFetch`)
            // can recurse indefinitely through `-[AXElement customActions]` /
            // `-[AXElement remoteParent]` when previews call
            // `Style().makeBody(configuration:)` directly — those views aren't
            // attached via the normal `.xxxStyle(_:)` DynamicProperty path, and
            // the AX bridge sometimes fails to resolve a stable parent. Hiding
            // the subtree from PreviewShell's introspector prevents the
            // SIGBUS / stack-guard crash. Production code is unaffected —
            // PreviewSurface is a `#Preview`-only host.
            .accessibilityHidden(true)
    }

    private var backgroundColor: Color {
        switch style {
            case .canvas: .black
            case .form:
                #if canImport(UIKit)
                    Color(uiColor: .systemGroupedBackground)
                #else
                    Color.gray.opacity(0.1)
                #endif
            case .plain:
                #if canImport(UIKit)
                    Color(uiColor: .systemBackground)
                #else
                    Color.white
                #endif
        }
    }
}
