import Foundation

/// One entry in the reorderable effect stack: a single effect (or the batched
/// Tone composite) plus its layer-level controls.
///
/// This is the ordering axis the layer system adds on top of the flat
/// `EditSnapshot` (design `Docs/Design/EffectLayerSystem.md`). In this slice
/// the layer is intentionally *thin*: ``kind`` selects which effect runs, but
/// the effect still reads its parameters from the one flat `EditSnapshot` at
/// render time — there is no per-layer parameter payload yet (that is the
/// typed-payload / snapshot-slice bridge of a later slice). A layer therefore
/// only carries *which* effect, *whether* it is on, and (reserved) *how* it
/// composites.
///
/// `Codable` / `Equatable` / `Sendable` from day one so later slices can
/// persist the stack, diff it for undo, and hand it across concurrency domains
/// without reshaping the type.
nonisolated struct EffectLayer: Identifiable, Equatable, Sendable, Codable {
    /// Stable identity for reordering, focus, and SwiftUI diffing. A fresh id
    /// is minted per layer so two layers of the same ``kind`` (a future
    /// capability) stay individually addressable.
    let id: UUID

    /// Which effect (or effect-group) this layer runs.
    var kind: EffectKind

    /// Layer on/off. A disabled layer is skipped at zero GPU cost by the
    /// executor — the non-destructive bypass that later subsumes the
    /// per-effect `<effect>Enabled` flags and the `enabledMask` bits.
    var isEnabled: Bool

    /// Mix of this layer's output over the accumulator beneath it, `0…1`.
    /// **Reserved:** only `1` is honored this slice — there is no compositing
    /// kernel yet, so the executor asserts on any other value and runs the
    /// full-opacity fast path. Opacity compositing lands with the
    /// `layer_composite` kernel in a later slice (design §4.3).
    var opacity: Float

    /// How this layer combines with the accumulator beneath it.
    /// **Reserved:** only ``BlendMode/normal`` exists this slice (see
    /// ``opacity``).
    var blendMode: BlendMode

    /// Creates a layer for `kind` with the identity layer-controls
    /// (enabled, full opacity, normal blend) — the values under which the
    /// executor runs its byte-identical fast path.
    init(
        id: UUID = UUID(),
        kind: EffectKind,
        isEnabled: Bool = true,
        opacity: Float = 1,
        blendMode: BlendMode = .normal
    ) {
        self.id = id
        self.kind = kind
        self.isEnabled = isEnabled
        self.opacity = opacity
        self.blendMode = blendMode
    }
}
