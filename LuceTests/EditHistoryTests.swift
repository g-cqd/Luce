import Testing

@testable import Luce

@Suite("EditHistory Tests")
struct EditHistoryTests {
    /// The history element is `PhotoEdit` (design §7). These tests exercise the
    /// stack mechanics over flat-only edits, so each `EditSnapshot` is wrapped
    /// in a `PhotoEdit` (nil layers) — the same equality/dedup behavior the
    /// undo history relies on.
    private func edit(_ snapshot: EditSnapshot) -> PhotoEdit {
        PhotoEdit(snapshot: snapshot)
    }

    @Test func preservesInitialSnapshot() {
        let initial = edit(EditSnapshot(sourceTemperature: 5200, exposure: 0.4))
        let history = EditHistory(initial: initial)

        #expect(history.current == initial)
        #expect(history.canUndo == false)
        #expect(history.canRedo == false)
    }

    @Test func undoAndRedoTraverseSnapshots() {
        var history = EditHistory(initial: edit(EditSnapshot(exposure: 0.5)))
        let next = edit(EditSnapshot(exposure: 1.25))

        history.push(next)

        #expect(history.current == next)
        #expect(history.canUndo == true)
        #expect(history.undo() == edit(EditSnapshot(exposure: 0.5)))
        #expect(history.canRedo == true)
        #expect(history.redo() == next)
    }

    @Test func branchEditDropsRedoHistory() {
        var history = EditHistory(initial: .identity)
        history.push(edit(EditSnapshot(exposure: 1.0)))
        history.push(edit(EditSnapshot(exposure: 2.0)))

        #expect(history.undo() == edit(EditSnapshot(exposure: 1.0)))

        history.push(edit(EditSnapshot(exposure: 1.5)))

        #expect(history.canRedo == false)
        #expect(history.current == edit(EditSnapshot(exposure: 1.5)))
    }

    @Test func maxEntriesEnforcesCapAndPreservesCurrentIndex() {
        var history = EditHistory(initial: .identity)

        for i in 1...EditHistory.maxEntries {
            history.push(edit(EditSnapshot(exposure: Float(i) * 0.1)))
        }

        // Should have exactly maxEntries snapshots (initial was pushed out)
        #expect(history.canUndo == true)

        // The current snapshot should be the last one pushed
        let expected = edit(EditSnapshot(exposure: Float(EditHistory.maxEntries) * 0.1))
        #expect(history.current == expected)

        // Pushing one more should still work and maintain the cap
        history.push(edit(EditSnapshot(exposure: 99.0)))
        #expect(history.current == edit(EditSnapshot(exposure: 99.0)))
        #expect(history.canUndo == true)

        // Undo should still reach back (not crash or go out of bounds)
        var undoCount = 0
        while history.canUndo {
            _ = history.undo()
            undoCount += 1
        }
        #expect(undoCount > 0)
        #expect(undoCount < EditHistory.maxEntries)
    }
}
