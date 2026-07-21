import Foundation
import Testing

@testable import Luce

/// Pure `EditLayerStackOps` transforms for the generic layer stack (design §5).
///
/// Unlike the superseded per-effect-kind ops there is **no frames-last
/// partition** — every generic layer holds a full edit and is freely
/// reorderable. The single structural invariant (the stack is never empty) is a
/// document concern (`LayerStackEditingTests`), so these tests cover the raw
/// value transforms: reorder, insert, remove, and the field setters.
@Suite("EditLayerStackOps")
struct EditLayerStackOpsTests {
    private func stack(_ names: String...) -> [EditLayer] {
        names.map { EditLayer(name: $0) }
    }

    @Test("move reorders with Array.move semantics")
    func moveReorders() {
        let s = stack("A", "B", "C")
        // Move C (index 2) to the front.
        let moved = EditLayerStackOps.move(s, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(moved.map(\.name) == ["C", "A", "B"])
        // Identity preserved (a reorder, not a rebuild).
        #expect(Set(moved.map(\.id)) == Set(s.map(\.id)))
    }

    @Test("move to the end reorders correctly")
    func moveToEnd() {
        let s = stack("A", "B", "C")
        let moved = EditLayerStackOps.move(s, fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(moved.map(\.name) == ["B", "C", "A"])
    }

    @Test("insert appends on top by default and at an index when asked")
    func insert() {
        let s = stack("A", "B")
        let appended = EditLayerStackOps.insert(EditLayer(name: "C"), into: s)
        #expect(appended.map(\.name) == ["A", "B", "C"])

        let inserted = EditLayerStackOps.insert(EditLayer(name: "X"), into: s, at: 1)
        #expect(inserted.map(\.name) == ["A", "X", "B"])
    }

    @Test("remove drops the layer with the id and no-ops when absent")
    func remove() {
        let s = stack("A", "B", "C")
        let removed = EditLayerStackOps.remove(id: s[1].id, from: s)
        #expect(removed.map(\.name) == ["A", "C"])

        let absent = EditLayerStackOps.remove(id: UUID(), from: s)
        #expect(absent == s)
    }

    @Test("setEnabled / setOpacity / setBlendMode / setName update the addressed layer only")
    func fieldSetters() {
        let s = stack("A", "B", "C")
        let targetID = s[1].id

        let toggled = EditLayerStackOps.setEnabled(id: targetID, isEnabled: false, in: s)
        #expect(toggled.map(\.isEnabled) == [true, false, true])

        let dimmed = EditLayerStackOps.setOpacity(id: targetID, opacity: 0.4, in: s)
        #expect(dimmed[1].opacity == 0.4)
        #expect(dimmed[0].opacity == 1 && dimmed[2].opacity == 1)

        let blended = EditLayerStackOps.setBlendMode(id: targetID, blendMode: .multiply, in: s)
        #expect(blended[1].blendMode == .multiply)

        let renamed = EditLayerStackOps.setName(id: targetID, name: "Renamed", in: s)
        #expect(renamed.map(\.name) == ["A", "Renamed", "C"])
    }

    @Test("setOpacity clamps to 0...1")
    func opacityClamps() {
        let s = stack("A")
        #expect(EditLayerStackOps.setOpacity(id: s[0].id, opacity: 2, in: s)[0].opacity == 1)
        #expect(EditLayerStackOps.setOpacity(id: s[0].id, opacity: -1, in: s)[0].opacity == 0)
    }
}
