import Foundation

/// Pure, value-level mutations of a reorderable `[EffectLayer]` stack.
///
/// This is the model core of the layer panel (design
/// `Docs/Design/EffectLayerSystem.md`, §5): reorder, add, remove, and toggle
/// are expressed here as pure `[EffectLayer] -> [EffectLayer]` transforms, with
/// **no** dependency on the document, pipeline, or undo machinery. The document
/// applies these and wraps each in exactly one undo step; keeping the transforms
/// pure makes the frames-last invariant and each operation's shape exhaustively
/// unit-testable without a live editor or Metal.
///
/// ### Frames stay terminal (O-3, design §4.4)
///
/// Frame kinds (``EffectKind/isTerminal``) extend the output canvas and render
/// through the pipeline's terminal stage, so they must always sit **after**
/// every non-terminal effect. Every operation here re-establishes that
/// partition via ``framesLast(_:)`` (a stable partition — relative order within
/// each half is preserved), so a reorder that would drag a frame out of the
/// terminal region, or a non-frame past it, is clamped back rather than
/// applied. The panel never offers frame kinds as addable this slice, so in
/// production the terminal partition is empty; the invariant is exercised by
/// unit tests over synthetic stacks and guards the model for when frame
/// execution folds into the layer loop.
nonisolated enum EffectStackOps {
    /// Stable-partitions `layers` so every terminal (frame) kind sits after
    /// every non-terminal kind, preserving the relative order within each half.
    /// Idempotent, and the invariant every other operation restores.
    static func framesLast(_ layers: [EffectLayer]) -> [EffectLayer] {
        layers.filter { !$0.kind.isTerminal } + layers.filter { $0.kind.isTerminal }
    }

    /// `true` when `layers` already satisfies the frames-last invariant — no
    /// non-terminal kind appears after a terminal kind.
    static func isFramesLast(_ layers: [EffectLayer]) -> Bool {
        var sawTerminal = false
        for layer in layers {
            if layer.kind.isTerminal {
                sawTerminal = true
            } else if sawTerminal {
                return false
            }
        }
        return true
    }

    /// Applies a SwiftUI `.onMove` reorder (`fromOffsets` → `toOffset`) and then
    /// re-clamps the frames-last partition. A move that would carry a frame out
    /// of the terminal region (or a non-frame past it) is therefore rejected —
    /// the returned stack keeps frames last regardless of the requested
    /// destination (design §4.4, O-3).
    static func move(
        _ layers: [EffectLayer],
        fromOffsets: IndexSet,
        toOffset: Int
    ) -> [EffectLayer] {
        // Reproduces SwiftUI's `Array.move(fromOffsets:toOffset:)` semantics
        // without importing SwiftUI into the processing layer: pull the moving
        // elements, remove them high-index-first (so earlier indices stay
        // valid), then insert at the destination adjusted for the removals that
        // preceded it.
        var result = layers
        let sources = fromOffsets.sorted()
        guard !sources.isEmpty, sources.allSatisfy(result.indices.contains) else {
            return framesLast(result)
        }
        let moving = sources.map { result[$0] }
        for index in sources.reversed() {
            result.remove(at: index)
        }
        let precedingRemovals = sources.filter { $0 < toOffset }.count
        let insertionIndex = max(0, min(toOffset - precedingRemovals, result.count))
        result.insert(contentsOf: moving, at: insertionIndex)
        return framesLast(result)
    }

    /// Inserts `layer` at a sensible position and re-clamps frames last. A
    /// non-terminal layer lands **before the first frame** (i.e. appended after
    /// the existing effects but ahead of any terminal stage); a terminal layer
    /// is appended. The new layer keeps its identity so focus/selection can
    /// target it immediately.
    static func insert(_ layer: EffectLayer, into layers: [EffectLayer]) -> [EffectLayer] {
        var result = layers
        if layer.kind.isTerminal {
            result.append(layer)
        } else {
            let boundary = result.firstIndex { $0.kind.isTerminal } ?? result.count
            result.insert(layer, at: boundary)
        }
        return framesLast(result)
    }

    /// Removes the layer with `id`. A no-op (returns the input) when absent.
    static func remove(id: EffectLayer.ID, from layers: [EffectLayer]) -> [EffectLayer] {
        layers.filter { $0.id != id }
    }

    /// Sets `isEnabled` on the layer with `id`, preserving its position and all
    /// other fields (the non-destructive bypass — the layer keeps its kind and
    /// controls). A no-op when `id` is absent or already at `isEnabled`.
    static func setEnabled(
        id: EffectLayer.ID,
        isEnabled: Bool,
        in layers: [EffectLayer]
    ) -> [EffectLayer] {
        layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.isEnabled = isEnabled
            return updated
        }
    }

    /// Sets `opacity` (clamped to `0…1`) on the layer with `id`, preserving its
    /// position and all other fields. A no-op when `id` is absent. Drives the
    /// per-layer opacity control (design §5.2, Slice 4) — a non-`1` value routes
    /// that layer through the `layer_composite` kernel.
    static func setOpacity(
        id: EffectLayer.ID,
        opacity: Float,
        in layers: [EffectLayer]
    ) -> [EffectLayer] {
        let clamped = max(0, min(opacity, 1))
        return layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.opacity = clamped
            return updated
        }
    }

    /// Sets `blendMode` on the layer with `id`, preserving its position and all
    /// other fields. A no-op when `id` is absent. Drives the per-layer blend
    /// picker (design §5.2, Slice 4) — anything but ``BlendMode/normal`` routes
    /// that layer through the `layer_composite` kernel.
    static func setBlendMode(
        id: EffectLayer.ID,
        blendMode: BlendMode,
        in layers: [EffectLayer]
    ) -> [EffectLayer] {
        layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.blendMode = blendMode
            return updated
        }
    }
}
