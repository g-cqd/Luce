import SwiftUI

/// Draws the trigger label for a `MoreMenu`.
///
/// Scope is deliberately narrow — the rendered output becomes the
/// Menu's `label:` slot. Menu items (Photo Info, Copy / Paste Edits,
/// Settings Guide, Reset), keyboard shortcuts, and the destructive
/// confirmation dialog are all shell-owned behavior.
@MainActor @preconcurrency
protocol MoreMenuStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = MoreMenuStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
