import SwiftUI

/// Semantic inputs for any `AdjustmentPanelStyle`.
///
/// Owns the arrangement of the category tab bar above the currently
/// selected adjustment section and the padding around that section.
/// Tab selection, capability-driven category visibility, the
/// `.id(...)` / `.transition(...)` wiring, and the cross-fade animation
/// all stay shell-owned.
struct AdjustmentPanelStyleConfiguration {
    /// Pre-composed `CategoryTabBar` bound to the shell's selection.
    ///
    /// `@State`. Style typically places it at the top.
    let tabBar: AnyView
    /// Currently selected section view (`LightSection`, `ColorSection`,
    /// …) already decorated with `.id(selection)` and
    /// `.transition(.opacity)` so the shell's outer `.animation(...)`
    /// can cross-fade between categories.
    let section: AnyView
}
