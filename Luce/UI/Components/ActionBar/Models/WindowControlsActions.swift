import Foundation

/// Inputs for window-level chrome controls (Inspector toggle + Fullscreen).
///
/// Used by `WindowControlsGroup` (regular layouts) and
/// `CompactFullscreenGroup` (the promoted fullscreen button on compact).
/// The latter only consumes `onToggleFullscreen`; the former also reads
/// `showInspector` for its accessibility label.
struct WindowControlsActions {
    let showInspector: Bool
    let onToggleInspector: () -> Void
    let onToggleFullscreen: () -> Void
}
