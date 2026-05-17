import SwiftUI

/// Semantic inputs for any `BottomDrawerStyle`.
///
/// The configuration is deliberately thin because the drawer's surface
/// is mostly behavior — drag, rubber-band, settle, haptics, preference
/// propagation — all of which stays shell-owned. What a style owns is
/// the *arrangement* (handle placement) and the *container chrome*
/// (background, corner radius, shadow) around the two visible slots.
///
/// | Slot         | Shell pre-wires                                      |
/// |--------------|------------------------------------------------------|
/// | `dragHandle` | `DrawerHandle(orientation: .horizontal)` with the    |
/// |              | `highPriorityGesture(DragGesture(...))` that drives  |
/// |              | rubber-band clamping, settle-target math, and the    |
/// |              | snap haptic on release. Styles typically place this  |
/// |              | at the top of the container.                         |
/// | `content`    | Caller-supplied drawer body, already resolved.       |
///
/// Appearance of the drag handle itself is governed by the ambient
/// `DrawerHandleStyle`; the bottom-drawer style does not re-decorate it.
struct BottomDrawerStyleConfiguration {
    /// `DrawerHandle` with the drag gesture pre-attached.
    ///
    /// A style must
    /// include this slot in its output — dropping it removes the only
    /// way to resize the drawer.
    let dragHandle: AnyView
    /// Caller-supplied drawer body.
    let content: AnyView
}
