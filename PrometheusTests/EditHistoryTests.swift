import Testing

@testable import Prometheus

@Suite("EditHistory Tests")
struct EditHistoryTests {
    @Test func preservesInitialSnapshot() {
        let initial = EditSnapshot(sourceTemperature: 5200, exposure: 0.4)
        let history = EditHistory(initialSnapshot: initial)

        #expect(history.current == initial)
        #expect(history.canUndo == false)
        #expect(history.canRedo == false)
    }

    @Test func undoAndRedoTraverseSnapshots() {
        var history = EditHistory(initialSnapshot: EditSnapshot(exposure: 0.5))
        let next = EditSnapshot(exposure: 1.25)

        history.push(next)

        #expect(history.current == next)
        #expect(history.canUndo == true)
        #expect(history.undo() == EditSnapshot(exposure: 0.5))
        #expect(history.canRedo == true)
        #expect(history.redo() == next)
    }

    @Test func branchEditDropsRedoHistory() {
        var history = EditHistory(initialSnapshot: .identity)
        history.push(EditSnapshot(exposure: 1.0))
        history.push(EditSnapshot(exposure: 2.0))

        #expect(history.undo() == EditSnapshot(exposure: 1.0))

        history.push(EditSnapshot(exposure: 1.5))

        #expect(history.canRedo == false)
        #expect(history.current == EditSnapshot(exposure: 1.5))
    }

    @Test func maxEntriesEnforcesCapAndPreservesCurrentIndex() {
        var history = EditHistory(initialSnapshot: .identity)

        for i in 1...EditHistory.maxEntries {
            history.push(EditSnapshot(exposure: Float(i) * 0.1))
        }

        // Should have exactly maxEntries snapshots (initial was pushed out)
        #expect(history.canUndo == true)

        // The current snapshot should be the last one pushed
        let expected = EditSnapshot(exposure: Float(EditHistory.maxEntries) * 0.1)
        #expect(history.current == expected)

        // Pushing one more should still work and maintain the cap
        history.push(EditSnapshot(exposure: 99.0))
        #expect(history.current == EditSnapshot(exposure: 99.0))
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
