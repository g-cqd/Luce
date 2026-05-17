import SwiftUI

/// Semantic inputs for any `EditorActionBarStyle`.
///
/// The shell pre-composes the full leading / trailing button trees (import,
/// history, content-discovery, fast preview, export, fullscreen, more menu,
/// window controls) because the visibility guards are driven by app state
/// (`hasImage`, `isCompact`, `isRegular`, `hasRAWData`) and must not be
/// duplicated inside styles. Each slot is handed to the style as an opaque
/// `AnyView`; the style only owns the outer layout and chrome.
struct EditorActionBarStyleConfiguration {
    /// `true` on compact horizontal size class.
    ///
    /// Styles may use this to tune
    /// inter-group spacing, padding, or iconography density.
    let isCompact: Bool
    /// `true` when a document is loaded.
    ///
    /// Styles may hide decorative chrome
    /// (e.g. trailing background) when the bar is import-only.
    let hasImage: Bool
    /// Pre-composed leading group: import control(s) + command-O hidden
    /// shortcut + (if `hasImage`) undo / redo.
    let leading: AnyView
    /// Pre-composed trailing group: content-discovery control(s), Fast.
    ///
    /// Preview toggle (if RAW), Export, compact Fullscreen, MoreMenu, and
    /// the regular-only Inspector / Fullscreen controls. Empty when
    /// `hasImage == false`.
    let trailing: AnyView
}
