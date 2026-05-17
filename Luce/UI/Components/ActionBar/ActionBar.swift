import SwiftUI

/// Atomic action-bar shell with `@ViewBuilder` slots for leading and
/// trailing groups.
///
/// Hosts compose group atoms (`ImportGroup`, `HistoryGroup`,
/// `ExportGroup`, …) inside the slots; `ActionBar` packages the resolved
/// views into an `EditorActionBarStyleConfiguration` and hands off to the
/// ambient `EditorActionBarStyle` for outer chrome (background, padding,
/// label/button/font styling).
///
/// Keeping the slots `@ViewBuilder` keeps composition idiomatic
/// (`if`/`switch` work) while the style-side keeps its `AnyView`
/// contract: visibility guards live in the call site, never in the
/// style. Off-editor screens can apply a different
/// `editorActionBarStyle` without re-implementing the layout grammar.
struct ActionBar<Leading: View, Trailing: View>: View {
    /// `true` on compact horizontal size class.
    ///
    /// Forwarded to the style
    /// so it can tune spacing / padding density. Group atoms read their
    /// own compact flags from their `*Actions` model — `ActionBar`
    /// doesn't propagate it down the tree.
    let isCompact: Bool
    /// `true` when a document is loaded.
    ///
    /// Styles use this to suppress
    /// trailing chrome on import-only bars.
    let hasImage: Bool
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.editorActionBarStyle) private var style

    var body: some View {
        let configuration = EditorActionBarStyleConfiguration(
            isCompact: isCompact,
            hasImage: hasImage,
            leading: AnyView(leading()),
            trailing: AnyView(trailing())
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
