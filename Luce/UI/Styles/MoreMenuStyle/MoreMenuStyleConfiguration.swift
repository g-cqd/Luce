import SwiftUI

/// Semantic inputs for any `MoreMenuStyle`.
///
/// The style surface is narrow by design: the menu's *trigger label*
/// is the only app-ownable pixel. Everything inside the popover
/// (item ordering, icons, keyboard shortcuts, the reset confirmation
/// dialog) is shell-behavior; the popover chrome itself is rendered
/// by the system `Menu` and cannot be restyled from here.
struct MoreMenuStyleConfiguration {
    /// Localized trigger title (defaults to "More" from the shell).
    let title: String
    /// SF Symbol name for the trigger glyph.
    let systemImage: String
}
