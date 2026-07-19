/// Maps ``EffectKind``s to concrete effects and defines the implicit default
/// stack.
///
/// This is the keyed counterpart to ``ImagePipeline/defaultEffects()``: where
/// the pipeline builds one fixed `ContiguousArray<AnyImageEffect>`, the layer
/// system needs to construct *one effect at a time* from a layer's ``kind``,
/// and to know the order the flat chain runs in so a default stack reproduces
/// it exactly.
///
/// Slice 1 keeps `defaultEffects()` as the untouched production source of
/// truth and reproduces its constructors here, one per kind. Two tests pin the
/// reproduction to the original: a name/order check (``makeEffect(for:)``
/// across ``defaultStack()`` matches `defaultEffects()` name-for-name, in
/// order) and a byte-identical render-parity check. A later slice folds the
/// two together so the pipeline builds itself from this registry (design §4.1).
nonisolated enum EffectRegistry {
    /// The effect kinds in the pipeline's physically-motivated execution
    /// order — identical to the sequence ``ImagePipeline/defaultEffects()``
    /// builds (lens stage before film chemistry before scan artifacts). See
    /// that method for the per-stage rationale; `EffectLayerParityTests` pins
    /// this list to it.
    nonisolated static let defaultOrder: [EffectKind] = [
        .tone,
        .subjectIsolation,
        .petzvalSwirl,
        .veilingGlare,
        .halation,
        .reticulation,
        .anamorphicFlare,
        .localContrast,
        .irAerochrome,
        .quickBokeh,
        .hdr,
        .chromaticAberration,
        .aperture,
        .tiltShift,
        .depthAtmosphere,
        .lightLeaks,
        .vignette,
        .grain,
        .blackAndWhite,
        .sabattier,
        .dustHairScratches,
        .newtonRings,
    ]

    /// The implicit default stack: one enabled, full-opacity, normal-blend
    /// layer per entry of ``defaultOrder``, in order. Run through
    /// ``PipelineExecutor/run(inputTexture:snapshot:effects:frames:metal:depthData:referenceDiagonal:layers:heapCapacity:)``'s
    /// layered path it renders byte-identically to the flat `defaultEffects()`
    /// chain — the invariant that makes the layer model non-regressing
    /// (design §9 Slice 1).
    ///
    /// Derived at render time from the flat snapshot; not yet persisted.
    nonisolated static func defaultStack() -> [EffectLayer] {
        defaultOrder.map { EffectLayer(kind: $0) }
    }

    /// Builds the concrete effect a layer of `kind` runs.
    ///
    /// An exact reproduction of the constructors in
    /// ``ImagePipeline/defaultEffects()``: each non-``EffectKind/tone`` kind is
    /// one `AnyImageEffect(FooEffect())`; ``EffectKind/tone`` is the same
    /// six-stage batched `CompositeCoreImageEffect` ("Tone"). Effects are pure
    /// and stateless, so a freshly built instance renders identically to the
    /// one the flat chain holds — which is what makes the layered path
    /// byte-identical.
    nonisolated static func makeEffect(for kind: EffectKind) -> AnyImageEffect {
        switch kind {
            case .tone:
                // Byte-for-byte the composite from `defaultEffects()`: the six
                // pure-CI stages batched into one `ciContext.render` (the
                // ProRAW OOM guard). Order is load-bearing — ShoulderRolloff
                // shapes pre-WB pixels; CrossProcess sees neutral-WB pixels
                // before the user's tone curve reshapes them.
                AnyImageEffect(
                    CompositeCoreImageEffect(
                        name: "Tone",
                        effects: [
                            AdjustmentsEffect(),
                            ShoulderRolloffEffect(),
                            TemperatureEffect(),
                            CrossProcessEffect(),
                            ToneCurveEffect(),
                            HSLEffect(),
                        ]
                    ))
            case .subjectIsolation: AnyImageEffect(SubjectIsolationEffect())
            case .petzvalSwirl: AnyImageEffect(PetzvalSwirlEffect())
            case .veilingGlare: AnyImageEffect(VeilingGlareEffect())
            case .halation: AnyImageEffect(HalationEffect())
            case .reticulation: AnyImageEffect(ReticulationEffect())
            case .anamorphicFlare: AnyImageEffect(AnamorphicFlareEffect())
            case .localContrast: AnyImageEffect(LocalContrastEffect())
            case .irAerochrome: AnyImageEffect(IRAerochromeEffect())
            case .quickBokeh: AnyImageEffect(QuickBokehEffect())
            case .hdr: AnyImageEffect(HDREffect())
            case .chromaticAberration: AnyImageEffect(ChromaticAberrationEffect())
            case .aperture: AnyImageEffect(ApertureEffect())
            case .tiltShift: AnyImageEffect(TiltShiftEffect())
            case .depthAtmosphere: AnyImageEffect(DepthAtmosphereEffect())
            case .lightLeaks: AnyImageEffect(LightLeaksEffect())
            case .vignette: AnyImageEffect(VignetteEffect())
            case .grain: AnyImageEffect(GrainEffect())
            case .blackAndWhite: AnyImageEffect(BlackAndWhiteEffect())
            case .sabattier: AnyImageEffect(SabattierEffect())
            case .dustHairScratches: AnyImageEffect(DustHairScratchesEffect())
            case .newtonRings: AnyImageEffect(NewtonRingsEffect())
        }
    }
}
