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
/// Frames (Polaroid border, sprocket holes) are modeled as **terminal** kinds
/// (``isTerminal``): the layer panel surfaces them for a uniform UI and the
/// reorder logic pins them to the end (design §4.4, O-3), but they still render
/// through ``ImagePipeline``'s separate terminal `frames` stage — they extend
/// the output canvas past the input and cannot feed back into the effect chain.
/// Slice 3 therefore keeps them **out of the executed/migrated effect stack**
/// (``EffectRegistry`` filters terminal kinds and ``PipelineExecutor`` skips
/// them), preserving byte-identical rendering; folding frame *execution* into
/// the layer loop is a later slice. The terminal kinds exist now so the
/// frames-last ordering invariant (``EffectStackOps``) is real and testable.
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

    // Terminal frame kinds — pinned last (design §4.4, O-3). See `isTerminal`.
    case polaroidBorder
    case sprocketHole

    /// Whether this kind is a **terminal** stage that must stay at the end of
    /// the stack (frames — they extend the canvas and run outside the effect
    /// chain, design §4.4). The reorderable-stack operations (``EffectStackOps``)
    /// keep terminal kinds pinned after every non-terminal kind, and the
    /// pipeline executor runs them through its separate terminal `frames` stage
    /// rather than the layer loop. Non-terminal (effect) kinds return `false`.
    var isTerminal: Bool {
        switch self {
            case .polaroidBorder, .sprocketHole: true
            default: false
        }
    }
}
