import SwiftUI

/// Chromeless default: no background, no corner rounding, no shadow.
/// Container surfaces like `BottomDrawerContainer` paint their own
/// backdrop and apply display-edge masking, so the primitive stays
/// neutral and composes cleanly inside any host.
///
/// `VStack(spacing: 0)` is load-bearing — the handle's own `.vertical`
/// padding (owned by `DefaultDrawerHandleStyle`) already provides the
/// breathing room between handle and content. An outer
/// `tokens.spacing.*` gap would double-pad.
struct DefaultBottomDrawerStyle: BottomDrawerStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            configuration.dragHandle
            configuration.content
        }
    }
}

#Preview("BottomDrawer · chromeless") {
    PreviewSurface(.plain) {
        DefaultBottomDrawerStyle().makeBody(
            configuration: BottomDrawerStyleConfiguration(
                dragHandle: AnyView(
                    DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.35).frame(
                        height: 44)
                ),
                content: AnyView(
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Drawer content row 1")
                        Text("Drawer content row 2")
                        Text("Drawer content row 3")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                )
            ))
    }
}
