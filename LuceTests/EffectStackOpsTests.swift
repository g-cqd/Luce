import Foundation
import Testing

@testable import Luce

/// Pure model tests for the reorderable-stack operations (design §5, §4.4).
///
/// These exercise ``EffectStackOps`` in isolation — no document, pipeline, or
/// undo — so the frames-last invariant (O-3) and the shape of each reorder /
/// add / remove / toggle are pinned without a live editor or Metal. Frame kinds
/// (``EffectKind/isTerminal``) stand in for the terminal partition the executor
/// runs last.
@Suite("EffectStackOps")
struct EffectStackOpsTests {
    // MARK: - Fixtures

    private static func stack(_ kinds: [EffectKind]) -> [EffectLayer] {
        kinds.map { EffectLayer(kind: $0) }
    }

    // MARK: - Frames-last partition

    @Test("framesLast stably partitions terminal (frame) kinds after all effects")
    func framesLastPartitions() {
        let input = Self.stack([.polaroidBorder, .tone, .sprocketHole, .grain, .vignette])
        let result = EffectStackOps.framesLast(input)

        // Non-terminal kinds keep their relative order; terminal kinds follow,
        // also in relative order.
        #expect(result.map(\.kind) == [.tone, .grain, .vignette, .polaroidBorder, .sprocketHole])
        #expect(EffectStackOps.isFramesLast(result))
    }

    @Test("framesLast is idempotent and identity-preserving")
    func framesLastIdempotent() {
        let input = Self.stack([.tone, .grain, .polaroidBorder])
        let once = EffectStackOps.framesLast(input)
        let twice = EffectStackOps.framesLast(once)
        #expect(once == twice)
        // Already frames-last ⇒ unchanged (same ids, same order).
        #expect(once == input)
    }

    @Test("isFramesLast detects a frame ahead of an effect")
    func isFramesLastDetectsViolation() {
        #expect(EffectStackOps.isFramesLast(Self.stack([.tone, .grain, .polaroidBorder])))
        #expect(!EffectStackOps.isFramesLast(Self.stack([.polaroidBorder, .tone])))
        #expect(EffectStackOps.isFramesLast(Self.stack([.tone, .vignette])))  // no frames at all
    }

    // MARK: - Reorder (with frames-last clamp)

    @Test("move reorders two effect layers")
    func moveReordersEffects() {
        let input = Self.stack([.tone, .vignette, .grain])
        // Move `.grain` (index 2) to the front.
        let result = EffectStackOps.move(input, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(result.map(\.kind) == [.grain, .tone, .vignette])
        // Identity is preserved for the moved layer.
        #expect(result.first?.id == input[2].id)
    }

    @Test("move rejects dragging a frame layer out of the terminal position")
    func moveRejectsFrameOutOfTerminal() {
        let input = Self.stack([.tone, .grain, .polaroidBorder])
        // Try to drag the frame (index 2) to the very front.
        let result = EffectStackOps.move(input, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        // The frames-last clamp puts it right back last — the move is rejected.
        #expect(result.map(\.kind) == [.tone, .grain, .polaroidBorder])
        #expect(EffectStackOps.isFramesLast(result))
    }

    @Test("move rejects dragging an effect layer past the terminal frame")
    func moveRejectsEffectPastFrame() {
        let input = Self.stack([.tone, .grain, .polaroidBorder])
        // Try to drag `.tone` (index 0) to the end (after the frame).
        let result = EffectStackOps.move(input, fromOffsets: IndexSet(integer: 0), toOffset: 3)
        // `.tone` lands after `.grain` but is clamped before the frame.
        #expect(result.map(\.kind) == [.grain, .tone, .polaroidBorder])
        #expect(EffectStackOps.isFramesLast(result))
    }

    // MARK: - Insert (before frames)

    @Test("insert places a new effect before any terminal frame")
    func insertEffectBeforeFrames() {
        let input = Self.stack([.tone, .polaroidBorder])
        let vignette = EffectLayer(kind: .vignette)
        let result = EffectStackOps.insert(vignette, into: input)
        #expect(result.map(\.kind) == [.tone, .vignette, .polaroidBorder])
        #expect(result.contains { $0.id == vignette.id })
    }

    @Test("insert appends a terminal frame at the end")
    func insertTerminalAppends() {
        let input = Self.stack([.tone, .grain])
        let frame = EffectLayer(kind: .sprocketHole)
        let result = EffectStackOps.insert(frame, into: input)
        #expect(result.map(\.kind) == [.tone, .grain, .sprocketHole])
        #expect(EffectStackOps.isFramesLast(result))
    }

    @Test("insert into an empty stack yields a single layer")
    func insertIntoEmpty() {
        let result = EffectStackOps.insert(EffectLayer(kind: .tone), into: [])
        #expect(result.map(\.kind) == [.tone])
    }

    // MARK: - Remove / toggle

    @Test("remove drops the addressed layer and no other")
    func removeDropsLayer() {
        let input = Self.stack([.tone, .vignette, .grain])
        let result = EffectStackOps.remove(id: input[1].id, from: input)
        #expect(result.map(\.kind) == [.tone, .grain])
    }

    @Test("remove of an absent id is a no-op")
    func removeAbsentIsNoOp() {
        let input = Self.stack([.tone])
        let result = EffectStackOps.remove(id: UUID(), from: input)
        #expect(result == input)
    }

    @Test("setEnabled flips only the addressed layer, preserving position and fields")
    func setEnabledFlipsOne() {
        let input = Self.stack([.tone, .vignette, .grain])
        let result = EffectStackOps.setEnabled(id: input[1].id, isEnabled: false, in: input)
        #expect(result.map(\.kind) == [.tone, .vignette, .grain])  // order preserved
        #expect(result.map(\.isEnabled) == [true, false, true])
        #expect(result.map(\.id) == input.map(\.id))  // identity preserved
    }
}
