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
}
