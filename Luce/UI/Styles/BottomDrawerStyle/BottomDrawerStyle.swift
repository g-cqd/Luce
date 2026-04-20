import SwiftUI

/// Draws a `BottomDrawer` given its semantic `Configuration`.
///
/// Unlike the other primitive styles, `BottomDrawerStyle` governs a
/// *container* — its output lives inside the drawer's fixed-height
/// overlay and is translated by the shell's `.offset(y:)` during drag.
/// A style implementation therefore should NOT apply its own
/// `.offset(...)` or `.frame(height:)` modifiers: the shell owns those.
///
/// Behavior that must not be dropped — the drag gesture, settle-target
/// math, rubber-band clamping, haptic snap on release, settled-detent
/// preference propagation, geometry inference — stays shell-owned.
@MainActor @preconcurrency
protocol BottomDrawerStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = BottomDrawerStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
