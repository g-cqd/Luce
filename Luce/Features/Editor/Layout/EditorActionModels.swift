import Foundation

/// Bundle of every typed `*Actions` model required to render the editor's
/// action surface (`EditorActionBar`, `CompactActionBar`, and the inline
/// Photo Info / Presets affordances inside the compact bar).
///
/// `EditorScreen` constructs one of these per render via
/// `EditorActionModelBuilder.build(…)` and hands it to both bars, so the
/// callback wiring is declared exactly once. Hosts that aren't the
/// editor (preset library, share-extension preview, future viewer) can
/// build a synthetic instance directly without touching the builder.
struct EditorActionModels {
    // MARK: - Layout flags

    /// `true` on compact horizontal size class.
    ///
    /// Forwarded to the
    /// `ActionBar` shell, used internally to switch the leading-group
    /// inter-spacing, and surfaced inside `*Actions` models so each
    /// group knows its own variant.
    let isCompact: Bool
    /// `true` when horizontal size class is `.regular` **or** `nil`.
    ///
    /// (matching the long-standing fallback). Gates the
    /// `WindowControlsGroup` (Inspector + Fullscreen).
    let isRegular: Bool
    /// `true` when a document is loaded.
    ///
    /// Drives both visibility of the
    /// trailing groups and the bar style's chrome decisions.
    let hasImage: Bool

    // MARK: - Per-group action sets

    let imports: ImportActions
    let history: HistoryActions
    let contentDiscovery: ContentDiscoveryActions
    let viewMode: ViewModeActions
    let export: ExportActions
    let windowControls: WindowControlsActions
    let overflow: OverflowMenuActions
}
