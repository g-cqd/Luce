import Foundation

/// Undo/redo stack for editing sessions.
///
/// Stores up to `maxEntries` edits. Push new states as the user makes
/// significant changes (debounced — not every slider tick). Navigate with
/// undo/redo. Codable for persistence across sessions.
///
/// The history **element is `PhotoEdit`** (design
/// `Docs/Design/EffectLayerSystem.md`, §7): each entry carries both the flat
/// `EditSnapshot` and the reorderable effect `layers`, so undo/redo round-trips
/// the layer stack (order, add/remove, enable) atomically with the snapshot —
/// not just the flat parameters. A single parameter edit still pushes exactly
/// one entry: the owned stack is reconciled (identity-stable) before each
/// commit, so an unchanged edit compares equal and the `push` dedup drops it.
nonisolated struct EditHistory: Codable, Sendable {
    private var edits: [PhotoEdit]
    private(set) var currentIndex: Int = 0

    /// Maximum number of history entries to retain.
    static let maxEntries = 50

    /// Whether undo is available.
    var canUndo: Bool { currentIndex > 0 }

    /// Whether redo is available.
    var canRedo: Bool { currentIndex < edits.count - 1 }

    /// The current edit.
    var current: PhotoEdit { edits[currentIndex] }

    init(initial: PhotoEdit = .identity) {
        self.edits = [initial]
        self.currentIndex = 0
    }

    /// Push a new edit onto the history stack.
    ///
    /// Discards any redo entries beyond the current position.
    mutating func push(_ edit: PhotoEdit) {
        // Don't push if identical to current
        guard edit != current else { return }

        // Truncate redo history
        if currentIndex < edits.count - 1 {
            edits.removeSubrange((currentIndex + 1)...)
        }

        edits.append(edit)
        currentIndex = edits.count - 1

        // Enforce max entries
        if edits.count > Self.maxEntries {
            let overflow = edits.count - Self.maxEntries
            edits.removeFirst(overflow)
            currentIndex = max(0, currentIndex - overflow)
        }
    }

    /// Step back one entry.
    ///
    /// Returns the restored edit, or nil if at the beginning.
    mutating func undo() -> PhotoEdit? {
        guard canUndo else { return nil }
        currentIndex -= 1
        return edits[currentIndex]
    }

    /// Step forward one entry.
    ///
    /// Returns the restored edit, or nil if at the end.
    mutating func redo() -> PhotoEdit? {
        guard canRedo else { return nil }
        currentIndex += 1
        return edits[currentIndex]
    }

    /// Reset to initial state.
    mutating func clear(to initial: PhotoEdit = .identity) {
        edits = [initial]
        currentIndex = 0
    }
}
