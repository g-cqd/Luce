import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor `BottomDrawer`
/// layout.
///
/// The default drawer is chromeless: no background, no corner rounding,
/// no shadow. Container surfaces (like `BottomDrawerContainer` in the
/// editor) paint their own backdrop and apply display-edge masking. The
/// primitive's default stays neutral so it composes cleanly inside any
/// host.
///
/// | Original literal         | Token path | Value |
/// |--------------------------|------------|-------|
/// | `VStack(spacing: 0)`     | literal 0  | 0     |
///
/// `spacing: 0` is load-bearing — the handle's own `.vertical` padding
/// (owned by `DefaultDrawerHandleStyle`) already provides the breathing
/// room between handle and content. An outer `tokens.spacing.*` gap
/// would double-pad.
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
