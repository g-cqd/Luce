/// Identifies which effect (or effect-group) a single ``EffectLayer`` runs.
///
/// One case per stage of the fixed Metal effect chain that
/// ``ImagePipeline/defaultEffects()`` builds today — the reorderable layer
/// system's new ordering axis (see `Docs/Design/EffectLayerSystem.md`). The
/// six-stage **Tone** composite is deliberately a *single* kind (``tone``)
/// rather than six: collapsing its pure-Core-Image stages into one
/// `ciContext.render` is the ProRAW OOM guard, and splitting it would cost one
/// extra render per extra tone layer (design §3.4, §4.3).
///
/// `String`-backed (not `Int`) so new kinds stay forward-compatible once the
/// stack is persisted in a later slice: an unknown raw string can decode to
/// "skip this layer" instead of corrupting an ordinal. `CaseIterable` for the
/// future effect picker and for the registry's completeness test.
///
/// Frames (Polaroid border, sprocket holes) are **not** modeled here this
/// slice: they extend the output canvas and run as a terminal stage outside
/// the effect chain (design §4.4), so they remain on ``ImagePipeline``'s
/// separate `frames` array until a later slice folds them in as pinned
/// terminal kinds.
///
/// Declaration order mirrors the pipeline's physically-motivated execution
/// order; ``EffectRegistry/defaultOrder`` is the authoritative sequence and a
/// test pins it to `defaultEffects()`.
nonisolated enum EffectKind: String, Codable, CaseIterable, Sendable {
    /// The batched **Tone** composite: Adjustments → ShoulderRolloff →
    /// Temperature → CrossProcess → ToneCurve → HSL, rendered in one pass.
    case tone

    case subjectIsolation
    case petzvalSwirl
    case veilingGlare
    case halation
    case reticulation
    case anamorphicFlare
    case localContrast
    case irAerochrome
    case quickBokeh
    case hdr
    case chromaticAberration
    case aperture
    case tiltShift
    case depthAtmosphere
    case lightLeaks
    case vignette
    case grain
    case blackAndWhite
    case sabattier
    case dustHairScratches
    case newtonRings
}
