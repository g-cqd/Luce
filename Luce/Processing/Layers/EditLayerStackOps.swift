import Foundation

/// Pure, value-level mutations of a reorderable `[EditLayer]` stack.
///
/// The model core of the layer panel (design `Docs/Design/EffectLayerSystem.md`,
/// §5): reorder, insert, and remove as pure `[EditLayer] -> [EditLayer]`
/// transforms with **no** dependency on the document, pipeline, or undo
/// machinery. The document applies these and wraps each in one undo step.
///
/// Unlike the superseded per-effect-kind ops there is **no frames-last
/// partition**: a generic layer holds a full edit (frames included, though only
/// the base layer's frame fields render — design §4.4), so every layer is freely
/// reorderable. The single structural invariant — **the stack is never empty**
/// (there is always a base) — is enforced by the document, which refuses to
/// remove the last layer; ``remove(id:from:)`` here is the raw transform.
nonisolated enum EditLayerStackOps {
    /// Applies a SwiftUI `.onMove` reorder (`fromOffsets` → `toOffset`) with the
    /// exact semantics of `Array.move(fromOffsets:toOffset:)`, without importing
    /// SwiftUI into the processing layer.
    ///
    /// Reordering can change which layer sits at index 0 (the base), and thus
    /// which layer's develop drives the sensor decode — an intentional
    /// consequence of a fully generic, freely-reorderable stack.
    static func move(
        _ layers: [EditLayer],
        fromOffsets: IndexSet,
        toOffset: Int
    ) -> [EditLayer] {
        var result = layers
        let sources = fromOffsets.sorted()
        guard !sources.isEmpty, sources.allSatisfy(result.indices.contains) else {
            return result
        }
        let moving = sources.map { result[$0] }
        for index in sources.reversed() {
            result.remove(at: index)
        }
        let precedingRemovals = sources.filter { $0 < toOffset }.count
        let insertionIndex = max(0, min(toOffset - precedingRemovals, result.count))
        result.insert(contentsOf: moving, at: insertionIndex)
        return result
    }

    /// Inserts `layer` at `index` (clamped to the valid range). A new generic
    /// layer stacks *on top of* the existing ones by default (appended), so the
    /// base stays at index 0.
    static func insert(_ layer: EditLayer, into layers: [EditLayer], at index: Int? = nil) -> [EditLayer] {
        var result = layers
        let target = index.map { max(0, min($0, result.count)) } ?? result.count
        result.insert(layer, at: target)
        return result
    }

    /// Removes the layer with `id`. A no-op (returns the input) when absent.
    /// The document guards the never-empty invariant before calling this.
    static func remove(id: EditLayer.ID, from layers: [EditLayer]) -> [EditLayer] {
        layers.filter { $0.id != id }
    }

    /// Sets `isEnabled` on the layer with `id`, preserving position and all other
    /// fields. A no-op when `id` is absent or already at `isEnabled`.
    static func setEnabled(id: EditLayer.ID, isEnabled: Bool, in layers: [EditLayer]) -> [EditLayer] {
        layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.isEnabled = isEnabled
            return updated
        }
    }

    /// Sets `opacity` (clamped `0…1`) on the layer with `id`. A no-op when absent.
    static func setOpacity(id: EditLayer.ID, opacity: Float, in layers: [EditLayer]) -> [EditLayer] {
        let clamped = max(0, min(opacity, 1))
        return layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.opacity = clamped
            return updated
        }
    }

    /// Sets `blendMode` on the layer with `id`. A no-op when absent.
    static func setBlendMode(id: EditLayer.ID, blendMode: BlendMode, in layers: [EditLayer]) -> [EditLayer] {
        layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.blendMode = blendMode
            return updated
        }
    }

    /// Sets `name` on the layer with `id`. A no-op when absent.
    static func setName(id: EditLayer.ID, name: String, in layers: [EditLayer]) -> [EditLayer] {
        layers.map { layer in
            guard layer.id == id else { return layer }
            var updated = layer
            updated.name = name
            return updated
        }
    }
}
