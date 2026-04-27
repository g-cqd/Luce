import Foundation

/// Typed bag of state + callbacks for Undo/Redo history controls.
struct HistoryActions {
    let canUndo: Bool
    let canRedo: Bool
    /// `true` while an undo/redo is in flight; disables both buttons to
    /// prevent re-entrant invocation while the engine is recomposing.
    let isApplying: Bool
    let onUndo: () -> Void
    let onRedo: () -> Void
}
