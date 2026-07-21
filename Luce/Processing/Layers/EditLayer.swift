import Foundation

/// One entry in the reorderable **generic edit stack**: a *full* edit (the whole
/// ``EditSnapshot`` — every Light/Color/Effects/Film/Optics control plus the RAW
/// develop fields) plus its layer-level compositing controls.
///
/// This is the user-redesigned layer model (design
/// `Docs/Design/EffectLayerSystem.md`). It **supersedes** the earlier
/// per-effect-kind `EffectLayer`, where a layer ran a *single* effect off a
/// shared flat snapshot. A generic layer is self-contained: it carries its own
/// `snapshot`, and the executor runs the **whole** post-develop effect chain on
/// it (design §4). The stack always has **at least one** layer — the *base*
/// (`layers[0]`), whose develop drives the single sensor→RGB decode; higher
/// layers stack on top and composite via ``opacity`` + ``blendMode``.
///
/// `Codable` / `Equatable` / `Sendable` so the stack persists on `PhotoEdit`,
/// diffs for undo, and crosses concurrency domains without reshaping the type.
nonisolated struct EditLayer: Identifiable, Equatable, Sendable, Codable {
    /// Stable identity for reordering, focus, and SwiftUI diffing. A fresh id is
    /// minted per layer so duplicated layers stay individually addressable.
    let id: UUID

    /// Human-readable name shown in the layer panel row ("Base", "Layer 2", …).
    var name: String

    /// The **full edit** this layer applies — the whole flat ``EditSnapshot``.
    /// Every layer runs the entire post-develop effect chain against this
    /// snapshot; the accumulator below it is the input. For the base layer the
    /// input is the RAW-developed source; for a higher layer it is the composite
    /// of everything beneath it (design §4).
    ///
    /// The snapshot's RAW-develop fields (`raw*`, `proRAWEnabled`, source
    /// metadata) are **only meaningful on the base layer**: the sensor→RGB decode
    /// runs once from the base's RAW settings; a higher layer has no sensor to
    /// re-develop, so its RAW fields are inert (design decision 1). Its frame
    /// fields are likewise inert — frames are a terminal whole-image stage driven
    /// by the base (design §4.4).
    var snapshot: EditSnapshot

    /// Layer on/off. A disabled layer is skipped at zero GPU cost by the
    /// executor — a non-destructive bypass that keeps the layer's snapshot.
    var isEnabled: Bool

    /// Mix of this layer's effect output over the accumulator beneath it, `0…1`.
    /// At `1` with ``BlendMode/normal`` the layer takes the executor's
    /// byte-identical fast path (its output *becomes* the accumulator); any other
    /// value routes through the `layer_composite` kernel (design §4.3).
    var opacity: Float

    /// How this layer combines with the accumulator beneath it. Anything other
    /// than ``BlendMode/normal`` composites through the `layer_composite` kernel
    /// (design §4.3); ``BlendMode/normal`` at full ``opacity`` is the fast path.
    var blendMode: BlendMode

    /// Whether this layer must composite through the `layer_composite` kernel
    /// rather than take the executor's fast path.
    ///
    /// The single predicate the executor branches on and the anchor of the
    /// byte-identity gate: a lone base layer at ``opacity`` `1` / ``BlendMode/normal``
    /// has this `false`, so the stack issues **zero** composite dispatches and
    /// renders byte-identically to the pre-rework flat chain (design §4.3).
    var requiresCompositing: Bool {
        opacity < 1 || blendMode != .normal
    }

    /// Creates a generic edit layer. Defaults are the byte-identical fast-path
    /// controls (enabled, full opacity, normal blend) over a neutral snapshot.
    init(
        id: UUID = UUID(),
        name: String = "Layer",
        snapshot: EditSnapshot = .identity,
        isEnabled: Bool = true,
        opacity: Float = 1,
        blendMode: BlendMode = .normal
    ) {
        self.id = id
        self.name = name
        self.snapshot = snapshot
        self.isEnabled = isEnabled
        self.opacity = opacity
        self.blendMode = blendMode
    }

    /// The default name for the bottom-most layer, whose develop is the
    /// meaningful one (design decision 1).
    static let baseName = "Base"
}
