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
        // Terminal frame kinds — always last (design §4.4, O-3). Filtered out of
        // the executed/migrated effect stack below (frames render through the
        // pipeline's separate terminal stage this slice), but present here so
        // `defaultOrder` still covers every `EffectKind` (parity test) and the
        // frames-last ordering has an authoritative anchor.
        .polaroidBorder,
        .sprocketHole,
    ]

    /// The **complete** default stack: one enabled, full-opacity, normal-blend
    /// layer per entry of ``defaultOrder``, in order — every effect kind, active
    /// or not. Run through
    /// ``PipelineExecutor/run(inputTexture:snapshot:effects:frames:metal:depthData:referenceDiagonal:layers:heapCapacity:)``'s
    /// layered path it renders byte-identically to the flat `defaultEffects()`
    /// chain (each layer self-skips via the effect's own `isActive`) — the
    /// invariant that makes the layer model non-regressing (design §9 Slice 1).
    ///
    /// This is the "every kind, in order" reference used by the parity / order
    /// pin tests and by a future effect picker. To migrate a *specific* flat
    /// edit into the equivalent stack (active kinds only) use
    /// ``defaultStack(for:)-(EditSnapshot)``.
    ///
    /// Derived at render time from the flat snapshot; not yet persisted.
    ///
    /// Terminal (frame) kinds are excluded: they render through the pipeline's
    /// separate terminal stage, not the layer loop (design §4.4), so the
    /// executed stack — and thus this parity anchor — is exactly the
    /// non-terminal effect chain. `defaultStackMapsOntoDefaultEffectsOrder`
    /// pins the result 1:1 onto `defaultEffects()`.
    nonisolated static func defaultStack() -> [EffectLayer] {
        defaultOrder.filter { !$0.isTerminal }.map { EffectLayer(kind: $0) }
    }

    /// Migrates a *specific* flat edit into its equivalent ordered layer stack:
    /// one enabled, full-opacity, normal-blend layer per effect that is
    /// **active** for `snapshot`, in ``defaultOrder``.
    ///
    /// This is the bit-identical bridge from the flat `EditSnapshot` to the
    /// layer model (design §3.3, the doc's `defaultStack(from:)`). Run through
    /// the executor's layered path it renders **byte-identical** to the flat
    /// `defaultEffects()` chain for `snapshot`: the flat chain runs the same
    /// effects in the same order (each self-skipping via `isActive`), and the
    /// executor re-gates every emitted layer by `isActive` too, so the two paths
    /// issue the identical `apply` sequence over identical (pure, stateless)
    /// effects. `EffectLayerExecutionTests` locks this in across neutral,
    /// single-effect, and multi-effect snapshots.
    ///
    /// Inactive stages emit **no layer** (design O-4: keep the migrated stack
    /// short and representative of the edit — the user adds effects explicitly).
    /// So a neutral snapshot migrates to an empty stack, an exposure-only edit to
    /// `[.tone]`, a vignette-only edit to `[.vignette]`, and so on. The `.tone`
    /// composite counts as active when *any* of its six sub-effects is
    /// (`CompositeCoreImageEffect.isActive`).
    ///
    /// Callers should pass the **masked** snapshot the executor will run with
    /// (both production entry points mask first, `EditSnapshot.masked()`) so the
    /// active set this computes matches the active set the executor gates on.
    /// Byte-identity holds regardless — the executor's per-layer `isActive` is
    /// the backstop — but masking keeps the migrated stack faithful to the edit.
    nonisolated static func defaultStack(for snapshot: EditSnapshot) -> [EffectLayer] {
        defaultOrder
            .filter { !$0.isTerminal }
            .filter { makeEffect(for: $0).isActive(for: snapshot) }
            .map { EffectLayer(kind: $0) }
    }

    /// ``defaultStack(for:)-(EditSnapshot)`` for the document's live edit buffer
    /// — the production migration entry (a legacy flat edit → its implicit
    /// default stack, design §9 Slice 2). Bridges through `EditSnapshot(from:)`;
    /// `@MainActor` because ``EditParameters`` is the live, main-actor-isolated
    /// source of truth for the flat edit.
    @MainActor
    static func defaultStack(for parameters: EditParameters) -> [EffectLayer] {
        defaultStack(for: EditSnapshot(from: parameters))
    }

    /// Re-projects `existing` onto the active set of `snapshot`, **preserving
    /// the identity and layer-level controls** of every layer whose ``kind``
    /// stays active, while appending fresh layers for newly-active kinds and
    /// dropping deactivated ones — the ordered result is exactly
    /// ``defaultStack(for:)-(EditSnapshot)`` in *kind* and *order*, but with
    /// stable ``EffectLayer/id``s.
    ///
    /// This is the document's one-directional **flat → stack projection** for
    /// Slice 2 (design §8 decision B). The document owns the stack but the flat
    /// `EditParameters` still drive editing, so the owned stack must track the
    /// flat active set as the user drags sliders. A blind re-derive
    /// (`defaultStack(for:)`) would mint a new `id` on every keystroke, so two
    /// `PhotoEdit`s over an unchanged edit would compare unequal — silently
    /// breaking the `Equatable` dedup the undo history and the render
    /// deduplicator rely on, and spuriously churning history. Reconciling
    /// against `existing` keeps ids stable across no-op refreshes (a settled
    /// slider re-projects to a value-equal stack), so **a single parameter edit
    /// still produces exactly one undo step**.
    ///
    /// The bidirectional half of decision B — a focused-layer edit *buffer* that
    /// selecting a layer loads and editing writes back — is deferred to Slice 3
    /// (O-1; there are no per-layer parameter payloads yet, so there is nothing
    /// to write back this slice). Byte-identity to the flat chain is unaffected:
    /// the projected kinds/order match `defaultStack(for:)` and the executor
    /// re-gates each layer by the effect's own `isActive`.
    nonisolated static func reconciledStack(
        _ existing: [EffectLayer],
        for snapshot: EditSnapshot
    ) -> [EffectLayer] {
        var byKind: [EffectKind: EffectLayer] = [:]
        for layer in existing where byKind[layer.kind] == nil {
            byKind[layer.kind] = layer
        }
        return defaultOrder
            .filter { !$0.isTerminal }
            .filter { makeEffect(for: $0).isActive(for: snapshot) }
            .map { byKind[$0] ?? EffectLayer(kind: $0) }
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
            case .polaroidBorder, .sprocketHole:
                // Unreachable: terminal (frame) kinds are never resolved to an
                // `ImageEffect`. They render through `ImagePipeline`'s terminal
                // `frames` stage, and every stack-building call site filters
                // them out (`defaultStack*`, `reconciledStack`) while the
                // executor skips them (`PipelineExecutor.run`, `where
                // !layer.kind.isTerminal`). Frame *execution* folds into the
                // layer loop in a later slice (design §4.4); until then this is
                // a hard guard against a terminal kind slipping into the chain.
                preconditionFailure(
                    "EffectRegistry.makeEffect called for terminal frame kind \(kind); "
                        + "frames render via the pipeline's terminal stage, not the effect chain.")
        }
    }

    // MARK: - Preset masking (Slice 5, design §4.1 / §6)

    /// The ``EditSnapshot/ParameterMask`` bits a layer of `kind` owns — the
    /// bridge-era counterpart to "which flat parameters this effect reads".
    ///
    /// This is the `ownedMask(for:)` the design anticipated (§4.1). It is the
    /// exact partition already encoded by ``PhotoEdit/apply(to:includedMask:)``
    /// (each effect's `set(bit) { … }` group) and by the ``EditSnapshot``
    /// per-effect mask aliases: every effect collapses its enable toggle,
    /// master intensity, and ancillaries onto one (or a few) bits. Used to
    /// generalize a preset's `includedMask` from flat-parameter selection to
    /// **layer/kind** selection (``resolvedPresetStack(_:onto:includedMask:)``):
    /// a layer is "included" when the mask intersects the bits its kind owns, so
    /// unchecking an effect in the save sheet excludes both its flat parameters
    /// *and* its layer.
    ///
    /// ``EffectKind/tone`` owns the whole batched Tone composite (Adjustments +
    /// ShoulderRolloff + Temperature + CrossProcess + ToneCurve + HSL) — every
    /// global-tone bit. ``EffectKind/quickBokeh`` and ``EffectKind/aperture``
    /// deliberately **share** ``EditSnapshot/ParameterMask/depthBokeh`` (they are
    /// alternate implementations of one concept — the same sharing the flat
    /// mask uses), so they include/exclude together. Terminal frame kinds map to
    /// their own frame bit for completeness even though they never appear in the
    /// executed effect stack.
    nonisolated static func ownedMask(for kind: EffectKind) -> EditSnapshot.ParameterMask {
        switch kind {
            case .tone:
                [
                    .exposure, .brightness, .highlights, .shadows, .whites, .blacks,
                    .contrast, .saturation, .vibrance, .temperature, .tint,
                    .shoulderRolloff, .crossProcess, .toneCurve, .hslAdjustments,
                ]
            case .subjectIsolation: .subjectIsolation
            case .petzvalSwirl: .petzvalSwirl
            case .veilingGlare: .veilingGlare
            case .halation: [.halation, .halationEnabled, .halationDepth]
            case .reticulation: .reticulation
            case .anamorphicFlare: .anamorphic
            case .localContrast: [.clarity, .texture]
            case .irAerochrome: .irAerochrome
            case .quickBokeh, .aperture: .depthBokeh
            case .hdr: [.hdrEnabled, .hdrIntensity]
            case .chromaticAberration:
                [
                    .chromaticAberrationIntensity, .chromaticAberrationRedShift,
                    .chromaticAberrationBlueShift, .chromaticAberrationDepth,
                ]
            case .tiltShift: .tiltShift
            case .depthAtmosphere: .depthAtmosphere
            case .lightLeaks: .lightLeaks
            case .vignette:
                [
                    .vignetteIntensity, .vignetteMidpoint, .vignetteRoundness,
                    .vignetteFeather, .vignetteHighlightPriority,
                ]
            case .grain:
                [
                    .grainNoiseMode, .grainIntensity, .grainSize, .grainRoughness,
                    .grainColorAmount, .grainLuminanceBias, .grainDepth,
                ]
            case .blackAndWhite: .blackAndWhiteEnabled
            case .sabattier: .sabattier
            case .dustHairScratches: .dustHairScratches
            case .newtonRings: .newtonRings
            case .polaroidBorder: .polaroidBorder
            case .sprocketHole: .sprocketHole
        }
    }

    /// The effect kinds a preset's `includedMask` selects: a kind is included
    /// when the mask intersects any bit its layer ``ownedMask(for:)``s. `nil`
    /// (or ``EditSnapshot/ParameterMask/all``) selects **every** kind — the
    /// legacy "apply everything" contract.
    nonisolated static func includedKinds(
        for mask: EditSnapshot.ParameterMask?
    ) -> Set<EffectKind> {
        guard let mask, mask != .all else { return Set(EffectKind.allCases) }
        return Set(EffectKind.allCases.filter { !ownedMask(for: $0).isDisjoint(with: mask) })
    }

    /// Resolves the ordered effect stack an applied preset installs on a target,
    /// generalizing `includedMask` from flat-parameter to **layer/kind**
    /// selection (design §6).
    ///
    /// - `nil` / ``EditSnapshot/ParameterMask/all`` mask (the common absolute
    ///   preset): the preset's **whole ordered stack** installs verbatim, so its
    ///   curated order / opacity / blend — the part the flat params cannot
    ///   express — is preserved exactly.
    /// - a partial mask: the preset contributes only its **included** kinds (in
    ///   preset order); the target keeps its **excluded** kinds (in target order,
    ///   appended after), and the frames-last invariant is re-clamped. Applied to
    ///   a fresh document (empty/default target) this is simply the preset's
    ///   selected layers — "apply only the selected part".
    ///
    /// Inclusion is per **kind** (whole effect), matching the flat mask's
    /// one-bit-per-effect granularity and the save sheet's per-effect toggles;
    /// two layers of the *same* kind are included/excluded together (the
    /// bridge-era same-kind limitation, §5.1). Pure and `nonisolated` so it is
    /// exhaustively unit-testable without a live editor.
    nonisolated static func resolvedPresetStack(
        _ preset: [EffectLayer],
        onto target: [EffectLayer],
        includedMask: EditSnapshot.ParameterMask?
    ) -> [EffectLayer] {
        guard let mask = includedMask, mask != .all else { return preset }
        let included = includedKinds(for: mask)
        let fromPreset = preset.filter { included.contains($0.kind) }
        let keptFromTarget = target.filter { !included.contains($0.kind) }
        return EffectStackOps.framesLast(fromPreset + keptFromTarget)
    }
}
