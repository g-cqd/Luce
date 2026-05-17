import Foundation

/// Undo/redo stack for editing sessions.
///
/// Stores up to `maxEntries` snapshots. Push new states as the user makes
/// significant changes (debounced — not every slider tick). Navigate with
/// undo/redo. Codable for persistence across sessions.
nonisolated struct EditHistory: Codable, Sendable {
    private var snapshots: [EditSnapshot]
    private(set) var currentIndex: Int = 0

    /// Maximum number of history entries to retain.
    static let maxEntries = 50

    /// Whether undo is available.
    var canUndo: Bool { currentIndex > 0 }

    /// Whether redo is available.
    var canRedo: Bool { currentIndex < snapshots.count - 1 }

    /// The current snapshot.
    var current: EditSnapshot { snapshots[currentIndex] }

    init(initialSnapshot: EditSnapshot = .identity) {
        self.snapshots = [initialSnapshot]
        self.currentIndex = 0
    }

    /// Push a new snapshot onto the history stack.
    ///
    /// Discards any redo entries beyond the current position.
    mutating func push(_ snapshot: EditSnapshot) {
        // Don't push if identical to current
        guard snapshot != current else { return }

        // Truncate redo history
        if currentIndex < snapshots.count - 1 {
            snapshots.removeSubrange((currentIndex + 1)...)
        }

        snapshots.append(snapshot)
        currentIndex = snapshots.count - 1

        // Enforce max entries
        if snapshots.count > Self.maxEntries {
            let overflow = snapshots.count - Self.maxEntries
            snapshots.removeFirst(overflow)
            currentIndex = max(0, currentIndex - overflow)
        }
    }

    /// Step back one entry.
    ///
    /// Returns the restored snapshot, or nil if at the beginning.
    mutating func undo() -> EditSnapshot? {
        guard canUndo else { return nil }
        currentIndex -= 1
        return snapshots[currentIndex]
    }

    /// Step forward one entry.
    ///
    /// Returns the restored snapshot, or nil if at the end.
    mutating func redo() -> EditSnapshot? {
        guard canRedo else { return nil }
        currentIndex += 1
        return snapshots[currentIndex]
    }

    /// Reset to initial state.
    mutating func clear(to initialSnapshot: EditSnapshot = .identity) {
        snapshots = [initialSnapshot]
        currentIndex = 0
    }
}
