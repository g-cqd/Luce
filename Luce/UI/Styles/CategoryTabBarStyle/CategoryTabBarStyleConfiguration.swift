import SwiftUI

/// Semantic inputs for any `CategoryTabBarStyle`.
///
/// Carries one element per category. Each `Item` exposes its SF
/// Symbol name, localized title, current selection state, and a
/// `select` closure that the shell has pre-wired to mutate the
/// selection binding and fire the selection haptic. The style
/// iterates the items and produces the bar — pill chrome, scroll
/// container, accessibility trait attachment are all style-owned.
struct CategoryTabBarStyleConfiguration {
    /// One tab's semantic payload. `id` is stable across re-renders so
    /// `ForEach` can diff cleanly.
    struct Item: Identifiable {
        let id: AnyHashable
        /// SF Symbol name for the tab glyph.
        let systemImage: String
        /// Localized title shown alongside the glyph.
        let title: String
        /// `true` when this item is currently active.
        ///
        /// Styles drive their
        /// "selected" chrome from this flag.
        let isSelected: Bool
        /// Fires when the user taps the item.
        ///
        /// Pre-wired by the shell to
        /// mutate the `selection` binding and emit the selection haptic.
        let select: () -> Void
    }

    /// Ordered items, one per category the bar displays.
    let items: [Item]
}
