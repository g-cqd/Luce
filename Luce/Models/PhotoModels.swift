import Foundation

nonisolated struct PhotoCapabilities: Sendable, Equatable, Codable {
    var hasRAWSource: Bool = false
    var isProRAW: Bool = false
    var supportsHDRAdjustments: Bool = false

    /// Whether the source carries capture-time depth (disparity / depth map
    /// / portrait-effects matte). Gates the Depth adjustment category, the
    /// same way `hasRAWSource` gates RAW-develop and `supportsHDRAdjustments`
    /// gates the HDR toggle. Seeded from `ImageDocument.detectDepth` at load.
    var supportsDepth: Bool = false

    // RAW-specific capabilities (queried from CIRAWFilter at load time)
    var supportsLensCorrection: Bool = false
    var supportsMoireReduction: Bool = false
    var supportsRawContrast: Bool = false
    var supportsHighlightRecovery: Bool = false

    var supportsRAWDevelopment: Bool { hasRAWSource }
    var supportsProRAWProcessing: Bool { isProRAW }
    var presentations: [PhotoCapabilityPresentation] {
        [
            PhotoCapabilityPresentation(
                title: "RAW Development",
                isAvailable: supportsRAWDevelopment,
                detail: supportsRAWDevelopment
                    ? "Available because this asset includes RAW sensor data."
                    : "Unavailable because this asset does not include RAW sensor data."
            ),
            PhotoCapabilityPresentation(
                title: "ProRAW Processing",
                isAvailable: supportsProRAWProcessing,
                detail: supportsProRAWProcessing
                    ? "Available because the source asset is Apple ProRAW."
                    : "Unavailable because the source asset is not Apple ProRAW."
            ),
            PhotoCapabilityPresentation(
                title: "HDR Adjustments",
                isAvailable: supportsHDRAdjustments,
                detail: supportsHDRAdjustments
                    ? "Available because the source carries HDR gain-map data."
                    : "Unavailable because the source does not expose HDR gain-map data."
            ),
            PhotoCapabilityPresentation(
                title: "Depth Effects",
                isAvailable: supportsDepth,
                detail: supportsDepth
                    ? "Available because the source carries captured depth or a portrait matte."
                    : "Unavailable because the source does not carry captured depth data."
            ),
        ]
    }
}

nonisolated struct PhotoCapabilityPresentation: Sendable, Equatable, Identifiable {
    var id: String { title }
    let title: String
    let isAvailable: Bool
    let detail: String
}

nonisolated struct PhotoAsset: Sendable, Equatable, Codable, Identifiable {
    struct Dimensions: Sendable, Equatable, Codable {
        var width: Int
        var height: Int

        static let zero = Dimensions(width: 0, height: 0)
    }

    var id: String { persistentID }
    var persistentID: String
    var metadata: ImageMetadata
    var dimensions: Dimensions
    var colorSpaceName: String?
    var capabilities: PhotoCapabilities

    static let empty = PhotoAsset(
        persistentID: "empty",
        metadata: ImageMetadata(),
        dimensions: .zero,
        colorSpaceName: nil,
        capabilities: PhotoCapabilities()
    )
}

nonisolated struct PhotoEdit: Sendable, Equatable, Codable {
    /// The **base** (bottom) layer's edit — the flat snapshot that drives the
    /// single RAW develop and is `layers[0]`'s content. Every non-layer consumer
    /// (RAW build, `apply(to:)`, export, rebase) reads the whole edit through
    /// here, so `snapshot == layers?.first?.snapshot` is the intended invariant
    /// (the document maintains it; back-compat migration seeds `layers` from it).
    var snapshot: EditSnapshot = .identity

    /// The reorderable **generic** edit stack (design
    /// `Docs/Design/EffectLayerSystem.md`, §3.2 / §6) — the user-redesigned model
    /// that supersedes the per-effect-kind `EffectLayer`. Each ``EditLayer``
    /// carries a *full* ``EditSnapshot``; the executor runs the whole effect
    /// chain per layer and composites via opacity/blend (design §4).
    ///
    ///   - `nil` on disk means a **legacy** edit: either a flat edit written
    ///     before the layer axis, or the superseded per-effect-kind layer shape
    ///     (a v1 blob). Both migrate to a single base layer on load
    ///     (``migratedBaseStack()`` / `ImageDocument.migrateLayers`), rendering
    ///     **byte-identically** to the pre-rework flat chain.
    ///   - non-`nil` is the persisted generic stack (`layers[0]` = base).
    ///
    /// The per-kind → generic content change is versioned by
    /// ``schemaVersion``/``currentSchemaVersion``: a v1 `layers` payload (per-kind
    /// shape) is dropped on decode and re-migrated to a base layer, so an old
    /// on-disk edit still loads and renders identically.
    var layers: [EditLayer]? = nil

    static let identity = PhotoEdit()

    /// The current persisted schema version. `1` = pre-rework (flat, or per-kind
    /// `layers`); `2` = generic `[EditLayer]` stack. Bumped for the layer-content
    /// change (design §6). Not part of value equality — it is a wire-format tag,
    /// written on encode and consulted on decode to gate the `layers` shape.
    static let currentSchemaVersion = 2

    init(snapshot: EditSnapshot = .identity, layers: [EditLayer]? = nil) {
        self.snapshot = snapshot
        self.layers = layers
    }

    @MainActor
    init(parameters: EditParameters, layers: [EditLayer]? = nil) {
        self.snapshot = EditSnapshot(from: parameters)
        self.layers = layers
    }

    // MARK: - Codable (schema-versioned for the generic-layer migration)

    private enum CodingKeys: String, CodingKey {
        case snapshot, layers, schemaVersion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.snapshot =
            try container.decodeIfPresent(EditSnapshot.self, forKey: .snapshot)
            ?? .identity
        // Absent `schemaVersion` ⇒ a pre-rework (v1) blob: it carries either no
        // `layers` key (a flat edit) or the superseded per-effect-kind layer
        // shape. Drop any v1 `layers` and migrate to a base layer on load — that
        // base layer renders byte-identically to the flat `snapshot`, so old
        // edits/presets keep looking exactly as before.
        let version = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        if version >= 2 {
            self.layers = try container.decodeIfPresent([EditLayer].self, forKey: .layers)
        } else {
            self.layers = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(snapshot, forKey: .snapshot)
        try container.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        // Omit the key when `nil` (a base-only edit stays compact), matching the
        // additive forward-compat convention.
        try container.encodeIfPresent(layers, forKey: .layers)
    }

    /// The generic stack this edit renders — the persisted `layers` when present,
    /// otherwise a single **base** layer synthesized from the flat `snapshot`
    /// (the `nil → base` back-compat migration, design §2/§6). A base-only stack
    /// renders byte-identically to the pre-rework flat chain.
    func migratedBaseStack() -> [EditLayer] {
        layers ?? [EditLayer(name: EditLayer.baseName, snapshot: snapshot)]
    }

    /// Copies fields from `snapshot` into `parameters`. With
    /// `includedMask` set, only fields whose bit is set are copied —
    /// excluded fields keep the target's value (selective preset
    /// apply). Nil = copy everything.
    @MainActor
    func apply(
        to parameters: EditParameters,
        includedMask: EditSnapshot.ParameterMask? = nil
    ) {
        let m = includedMask ?? .all
        func set(_ bit: EditSnapshot.ParameterMask, _ write: () -> Void) {
            if m.contains(bit) { write() }
        }

        set(.proRAWEnabled) { parameters.proRAWEnabled = snapshot.proRAWEnabled }
        set(.rawExposure) { parameters.rawExposure = snapshot.rawExposure }
        set(.rawTemperatureEnabled) {
            parameters.rawTemperatureEnabled = snapshot.rawTemperatureEnabled
        }
        set(.rawTemperature) { parameters.rawTemperature = snapshot.rawTemperature }
        set(.rawTint) { parameters.rawTint = snapshot.rawTint }
        set(.rawNoiseReduction) { parameters.rawNoiseReduction = snapshot.rawNoiseReduction }
        set(.rawColorNoiseReduction) {
            parameters.rawColorNoiseReduction = snapshot.rawColorNoiseReduction
        }
        set(.rawSharpness) { parameters.rawSharpness = snapshot.rawSharpness }
        set(.rawDetail) { parameters.rawDetail = snapshot.rawDetail }
        set(.rawLocalToneMap) { parameters.rawLocalToneMap = snapshot.rawLocalToneMap }
        set(.rawBoostAmount) { parameters.rawBoostAmount = snapshot.rawBoostAmount }
        set(.rawBoostShadowAmount) {
            parameters.rawBoostShadowAmount = snapshot.rawBoostShadowAmount
        }
        set(.rawShadowBias) { parameters.rawShadowBias = snapshot.rawShadowBias }
        set(.rawContrast) { parameters.rawContrast = snapshot.rawContrast }
        set(.rawEDRAmount) { parameters.rawEDRAmount = snapshot.rawEDRAmount }
        set(.rawMoireReduction) { parameters.rawMoireReduction = snapshot.rawMoireReduction }
        set(.rawLensCorrectionEnabled) {
            parameters.rawLensCorrectionEnabled = snapshot.rawLensCorrectionEnabled
        }
        set(.rawGamutMappingEnabled) {
            parameters.rawGamutMappingEnabled = snapshot.rawGamutMappingEnabled
        }
        set(.rawHighlightRecoveryEnabled) {
            parameters.rawHighlightRecoveryEnabled = snapshot.rawHighlightRecoveryEnabled
        }
        set(.exposure) { parameters.exposure = snapshot.exposure }
        set(.brightness) { parameters.brightness = snapshot.brightness }
        set(.highlights) { parameters.highlights = snapshot.highlights }
        set(.shadows) { parameters.shadows = snapshot.shadows }
        set(.temperature) { parameters.temperature = snapshot.temperature }
        set(.tint) { parameters.tint = snapshot.tint }
        set(.whites) { parameters.whites = snapshot.whites }
        set(.blacks) { parameters.blacks = snapshot.blacks }
        set(.contrast) { parameters.contrast = snapshot.contrast }
        set(.saturation) { parameters.saturation = snapshot.saturation }
        set(.vibrance) { parameters.vibrance = snapshot.vibrance }
        set(.halationEnabled) { parameters.halationEnabled = snapshot.halationEnabled }
        set(.halation) { parameters.halation = snapshot.halation }
        set(.clarity) { parameters.clarity = snapshot.clarity }
        set(.texture) { parameters.texture = snapshot.texture }
        set(.hdrEnabled) { parameters.hdrEnabled = snapshot.hdrEnabled }
        set(.hdrIntensity) { parameters.hdrIntensity = snapshot.hdrIntensity }
        set(.blackAndWhiteEnabled) {
            parameters.blackAndWhiteEnabled = snapshot.blackAndWhiteEnabled
        }
        set(.vignetteIntensity) { parameters.vignetteIntensity = snapshot.vignetteIntensity }
        set(.vignetteMidpoint) { parameters.vignetteMidpoint = snapshot.vignetteMidpoint }
        set(.vignetteRoundness) { parameters.vignetteRoundness = snapshot.vignetteRoundness }
        set(.vignetteFeather) { parameters.vignetteFeather = snapshot.vignetteFeather }
        set(.vignetteHighlightPriority) {
            parameters.vignetteHighlightPriority = snapshot.vignetteHighlightPriority
        }
        set(.grainNoiseMode) { parameters.grainNoiseMode = snapshot.grainNoiseMode }
        set(.grainIntensity) { parameters.grainIntensity = snapshot.grainIntensity }
        set(.grainSize) { parameters.grainSize = snapshot.grainSize }
        set(.grainRoughness) { parameters.grainRoughness = snapshot.grainRoughness }
        set(.grainColorAmount) { parameters.grainColorAmount = snapshot.grainColorAmount }
        set(.grainLuminanceBias) { parameters.grainLuminanceBias = snapshot.grainLuminanceBias }
        set(.chromaticAberrationIntensity) {
            parameters.chromaticAberrationIntensity = snapshot.chromaticAberrationIntensity
        }
        set(.chromaticAberrationRedShift) {
            parameters.chromaticAberrationRedShift = snapshot.chromaticAberrationRedShift
        }
        set(.chromaticAberrationBlueShift) {
            parameters.chromaticAberrationBlueShift = snapshot.chromaticAberrationBlueShift
        }

        // Film / optics primitives — one bit governs each whole effect
        // (enable toggle + master intensity + ancillaries), matching the
        // preset-mask granularity in `ParameterMask` and `masked()`.
        set(.anamorphic) {
            parameters.anamorphicEnabled = snapshot.anamorphicEnabled
            parameters.anamorphic = snapshot.anamorphic
            parameters.anamorphicStreakRatio = snapshot.anamorphicStreakRatio
            parameters.anamorphicTint = snapshot.anamorphicTint
        }
        set(.lightLeaks) {
            parameters.lightLeaksEnabled = snapshot.lightLeaksEnabled
            parameters.lightLeaksIntensity = snapshot.lightLeaksIntensity
            parameters.lightLeaksEdge = snapshot.lightLeaksEdge
            parameters.lightLeaksColor = snapshot.lightLeaksColor
            parameters.lightLeaksFalloff = snapshot.lightLeaksFalloff
            parameters.lightLeaksNoiseScale = snapshot.lightLeaksNoiseScale
            parameters.lightLeaksSeed = snapshot.lightLeaksSeed
        }
        set(.petzvalSwirl) {
            parameters.petzvalSwirlEnabled = snapshot.petzvalSwirlEnabled
            parameters.petzvalSwirl = snapshot.petzvalSwirl
            parameters.petzvalSwirlStrength = snapshot.petzvalSwirlStrength
            parameters.petzvalFocusRadius = snapshot.petzvalFocusRadius
            parameters.petzvalBokehSize = snapshot.petzvalBokehSize
        }
        set(.dustHairScratches) {
            parameters.dustHairScratchesEnabled = snapshot.dustHairScratchesEnabled
            parameters.dustHairScratches = snapshot.dustHairScratches
            parameters.dustDensity = snapshot.dustDensity
            parameters.hairCount = snapshot.hairCount
            parameters.scratchCount = snapshot.scratchCount
            parameters.artifactPolarity = snapshot.artifactPolarity
            parameters.dustHairScratchesSeed = snapshot.dustHairScratchesSeed
        }
        set(.crossProcess) {
            parameters.crossProcessEnabled = snapshot.crossProcessEnabled
            parameters.crossProcess = snapshot.crossProcess
            parameters.crossProcessShadowBias = snapshot.crossProcessShadowBias
            parameters.crossProcessHighlightBias = snapshot.crossProcessHighlightBias
            parameters.crossProcessSaturationBoost = snapshot.crossProcessSaturationBoost
            parameters.crossProcessContrastBoost = snapshot.crossProcessContrastBoost
        }
        set(.shoulderRolloff) {
            parameters.shoulderRolloffEnabled = snapshot.shoulderRolloffEnabled
            parameters.shoulderRolloff = snapshot.shoulderRolloff
            parameters.shoulderKneePoint = snapshot.shoulderKneePoint
            parameters.shoulderStrength = snapshot.shoulderStrength
            parameters.shoulderWarmth = snapshot.shoulderWarmth
        }
        set(.veilingGlare) {
            parameters.veilingGlareEnabled = snapshot.veilingGlareEnabled
            parameters.veilingGlare = snapshot.veilingGlare
            parameters.veilingGlareBlurRatio = snapshot.veilingGlareBlurRatio
            parameters.veilingGlareTint = snapshot.veilingGlareTint
            parameters.veilingGlareContrastReduction = snapshot.veilingGlareContrastReduction
        }

        // Depth primitives. QuickBokeh + Aperture share `depthBokeh`.
        set(.depthBokeh) {
            parameters.quickBokehEnabled = snapshot.quickBokehEnabled
            parameters.quickBokeh = snapshot.quickBokeh
            parameters.quickBokehAperture = snapshot.quickBokehAperture
            parameters.quickBokehFocusPoint = snapshot.quickBokehFocusPoint
            parameters.quickBokehUseDepth = snapshot.quickBokehUseDepth
            parameters.apertureEnabled = snapshot.apertureEnabled
            parameters.aperture = snapshot.aperture
            parameters.apertureValue = snapshot.apertureValue
            parameters.apertureFocusDisparity = snapshot.apertureFocusDisparity
            parameters.apertureTransitionRange = snapshot.apertureTransitionRange
            parameters.apertureShape = snapshot.apertureShape
            parameters.apertureHighlightBoost = snapshot.apertureHighlightBoost
            parameters.apertureSwirlAmount = snapshot.apertureSwirlAmount
            parameters.apertureUseDepth = snapshot.apertureUseDepth
        }
        set(.subjectIsolation) {
            parameters.subjectIsolationEnabled = snapshot.subjectIsolationEnabled
            parameters.subjectIsolation = snapshot.subjectIsolation
            parameters.subjectIsolationSubjectSat = snapshot.subjectIsolationSubjectSat
            parameters.subjectIsolationBackgroundSat = snapshot.subjectIsolationBackgroundSat
            parameters.subjectIsolationSubjectExp = snapshot.subjectIsolationSubjectExp
            parameters.subjectIsolationBackgroundExp = snapshot.subjectIsolationBackgroundExp
            parameters.subjectIsolationSubjectHue = snapshot.subjectIsolationSubjectHue
            parameters.subjectIsolationBackgroundHue = snapshot.subjectIsolationBackgroundHue
            parameters.subjectIsolationFeather = snapshot.subjectIsolationFeather
            parameters.subjectIsolationInvert = snapshot.subjectIsolationInvert
            parameters.subjectIsolationUseDepth = snapshot.subjectIsolationUseDepth
        }
        set(.depthAtmosphere) {
            parameters.depthAtmosphereEnabled = snapshot.depthAtmosphereEnabled
            parameters.depthAtmosphere = snapshot.depthAtmosphere
            parameters.depthAtmosphereDensity = snapshot.depthAtmosphereDensity
            parameters.depthAtmosphereHazeColor = snapshot.depthAtmosphereHazeColor
            parameters.depthAtmosphereNearDisparity = snapshot.depthAtmosphereNearDisparity
            parameters.depthAtmosphereFarDisparity = snapshot.depthAtmosphereFarDisparity
            parameters.depthAtmosphereUseDepth = snapshot.depthAtmosphereUseDepth
        }
        set(.tiltShift) {
            parameters.tiltShiftEnabled = snapshot.tiltShiftEnabled
            parameters.tiltShift = snapshot.tiltShift
            parameters.tiltShiftFocusBandY = snapshot.tiltShiftFocusBandY
            parameters.tiltShiftBandWidth = snapshot.tiltShiftBandWidth
            parameters.tiltShiftTransitionWidth = snapshot.tiltShiftTransitionWidth
            parameters.tiltShiftTiltAngle = snapshot.tiltShiftTiltAngle
            parameters.tiltShiftMaxBlurRadius = snapshot.tiltShiftMaxBlurRadius
            parameters.tiltShiftUseDepth = snapshot.tiltShiftUseDepth
            parameters.tiltShiftDepthBlendStrength = snapshot.tiltShiftDepthBlendStrength
            parameters.tiltShiftFocusDisparity = snapshot.tiltShiftFocusDisparity
            parameters.tiltShiftDepthTransitionRange = snapshot.tiltShiftDepthTransitionRange
        }

        // Depth-gating overlays on existing effects.
        set(.halationDepth) {
            parameters.halationUseDepth = snapshot.halationUseDepth
            parameters.halationDepthGateMin = snapshot.halationDepthGateMin
            parameters.halationDepthGateMax = snapshot.halationDepthGateMax
            parameters.halationDepthFeather = snapshot.halationDepthFeather
        }
        set(.grainDepth) {
            parameters.grainUseDepth = snapshot.grainUseDepth
            parameters.grainFocusDisparity = snapshot.grainFocusDisparity
            parameters.grainFocusGrainScale = snapshot.grainFocusGrainScale
            parameters.grainDefocusGrainScale = snapshot.grainDefocusGrainScale
        }
        set(.chromaticAberrationDepth) {
            parameters.chromaticAberrationUseDepth = snapshot.chromaticAberrationUseDepth
            parameters.chromaticAberrationFocusDisparity =
                snapshot.chromaticAberrationFocusDisparity
            parameters.chromaticAberrationOutOfFocusBoost =
                snapshot.chromaticAberrationOutOfFocusBoost
        }

        // Stylistic accents.
        set(.sabattier) {
            parameters.sabattierEnabled = snapshot.sabattierEnabled
            parameters.sabattier = snapshot.sabattier
            parameters.sabattierReverseThreshold = snapshot.sabattierReverseThreshold
            parameters.sabattierReverseStrength = snapshot.sabattierReverseStrength
            parameters.sabattierEdgeThreshold = snapshot.sabattierEdgeThreshold
            parameters.sabattierEdgeBoost = snapshot.sabattierEdgeBoost
        }
        set(.reticulation) {
            parameters.reticulationEnabled = snapshot.reticulationEnabled
            parameters.reticulation = snapshot.reticulation
            parameters.reticulationCellSize = snapshot.reticulationCellSize
            parameters.reticulationEdgeWidth = snapshot.reticulationEdgeWidth
            parameters.reticulationBumpStrength = snapshot.reticulationBumpStrength
            parameters.reticulationDarkAmount = snapshot.reticulationDarkAmount
            parameters.reticulationSeed = snapshot.reticulationSeed
        }
        set(.newtonRings) {
            parameters.newtonRingsEnabled = snapshot.newtonRingsEnabled
            parameters.newtonRings = snapshot.newtonRings
            parameters.newtonRingsCenterX = snapshot.newtonRingsCenterX
            parameters.newtonRingsCenterY = snapshot.newtonRingsCenterY
            parameters.newtonRingsSpacing = snapshot.newtonRingsSpacing
            parameters.newtonRingsStrength = snapshot.newtonRingsStrength
            parameters.newtonRingsFlatRegionSensitivity = snapshot.newtonRingsFlatRegionSensitivity
        }
        set(.irAerochrome) {
            parameters.irAerochromeEnabled = snapshot.irAerochromeEnabled
            parameters.irAerochrome = snapshot.irAerochrome
            parameters.irAerochromeFoliageStrength = snapshot.irAerochromeFoliageStrength
            parameters.irAerochromeSkyStrength = snapshot.irAerochromeSkyStrength
            parameters.irAerochromeSkinStrength = snapshot.irAerochromeSkinStrength
            parameters.irAerochromeFoliageDetectThreshold =
                snapshot.irAerochromeFoliageDetectThreshold
        }

        // Frames.
        set(.polaroidBorder) {
            parameters.polaroidBorderEnabled = snapshot.polaroidBorderEnabled
            parameters.polaroidBorderAgedness = snapshot.polaroidBorderAgedness
        }
        set(.sprocketHole) {
            parameters.sprocketHoleEnabled = snapshot.sprocketHoleEnabled
            parameters.sprocketHoleIntensity = snapshot.sprocketHoleIntensity
        }

        // Tone curve & Color Mix (each one preset bit).
        set(.toneCurve) { parameters.toneCurve = snapshot.toneCurve }
        set(.hslAdjustments) { parameters.hslAdjustments = snapshot.hslAdjustments }

        // Enable-mask (bypass state). Transfer only the *included* bits so a
        // selective preset apply doesn't stomp the target's bypass flags for
        // effects it isn't copying; a full apply (`m == .all`) copies it
        // wholesale. `hslImplementation` is an app-wide setting, not an
        // `EditParameters` field, so it is deliberately not applied here.
        parameters.enabledMask =
            parameters.enabledMask.subtracting(m)
            .union(snapshot.enabledMask.intersection(m))
    }

    /// Re-anchors every Float parameter onto a new baseline so the
    /// user's *delta* — "+0.30 EV, +200 K warmer than source" —
    /// survives across photos with different native WB / exposure.
    ///
    /// Booleans and the grain-mode enum copy absolute — their
    /// "difference" has no arithmetic meaning. `sourceTemperature` /
    /// `sourceHasHDRData` are source-photo metadata and stay on the
    /// target's parameters; this function never overwrites them.
    func rebased(from fromBaseline: EditSnapshot, to toBaseline: EditSnapshot) -> PhotoEdit {
        let s = snapshot
        func rebase(_ cur: Float, _ from: Float, _ to: Float) -> Float {
            to + (cur - from)
        }

        let newSnapshot = EditSnapshot(
            sourceTemperature: s.sourceTemperature,
            sourceHasHDRData: s.sourceHasHDRData,
            rawExposure: rebase(s.rawExposure, fromBaseline.rawExposure, toBaseline.rawExposure),
            rawTemperatureEnabled: s.rawTemperatureEnabled,
            rawTemperature: rebase(
                s.rawTemperature, fromBaseline.rawTemperature, toBaseline.rawTemperature),
            rawTint: rebase(s.rawTint, fromBaseline.rawTint, toBaseline.rawTint),
            rawNoiseReduction: rebase(
                s.rawNoiseReduction, fromBaseline.rawNoiseReduction, toBaseline.rawNoiseReduction),
            rawColorNoiseReduction: rebase(
                s.rawColorNoiseReduction, fromBaseline.rawColorNoiseReduction,
                toBaseline.rawColorNoiseReduction),
            rawSharpness: rebase(
                s.rawSharpness, fromBaseline.rawSharpness, toBaseline.rawSharpness),
            rawDetail: rebase(s.rawDetail, fromBaseline.rawDetail, toBaseline.rawDetail),
            rawLocalToneMap: rebase(
                s.rawLocalToneMap, fromBaseline.rawLocalToneMap, toBaseline.rawLocalToneMap),
            rawBoostAmount: rebase(
                s.rawBoostAmount, fromBaseline.rawBoostAmount, toBaseline.rawBoostAmount),
            rawBoostShadowAmount: rebase(
                s.rawBoostShadowAmount, fromBaseline.rawBoostShadowAmount,
                toBaseline.rawBoostShadowAmount),
            rawShadowBias: rebase(
                s.rawShadowBias, fromBaseline.rawShadowBias, toBaseline.rawShadowBias),
            rawContrast: rebase(s.rawContrast, fromBaseline.rawContrast, toBaseline.rawContrast),
            rawEDRAmount: rebase(
                s.rawEDRAmount, fromBaseline.rawEDRAmount, toBaseline.rawEDRAmount),
            rawMoireReduction: rebase(
                s.rawMoireReduction, fromBaseline.rawMoireReduction, toBaseline.rawMoireReduction),
            rawLensCorrectionEnabled: s.rawLensCorrectionEnabled,
            rawGamutMappingEnabled: s.rawGamutMappingEnabled,
            rawHighlightRecoveryEnabled: s.rawHighlightRecoveryEnabled,
            proRAWEnabled: s.proRAWEnabled,
            exposure: rebase(s.exposure, fromBaseline.exposure, toBaseline.exposure),
            brightness: rebase(s.brightness, fromBaseline.brightness, toBaseline.brightness),
            highlights: rebase(s.highlights, fromBaseline.highlights, toBaseline.highlights),
            shadows: rebase(s.shadows, fromBaseline.shadows, toBaseline.shadows),
            temperature: rebase(s.temperature, fromBaseline.temperature, toBaseline.temperature),
            tint: rebase(s.tint, fromBaseline.tint, toBaseline.tint),
            whites: rebase(s.whites, fromBaseline.whites, toBaseline.whites),
            blacks: rebase(s.blacks, fromBaseline.blacks, toBaseline.blacks),
            contrast: rebase(s.contrast, fromBaseline.contrast, toBaseline.contrast),
            saturation: rebase(s.saturation, fromBaseline.saturation, toBaseline.saturation),
            vibrance: rebase(s.vibrance, fromBaseline.vibrance, toBaseline.vibrance),
            halationEnabled: s.halationEnabled,
            halation: rebase(s.halation, fromBaseline.halation, toBaseline.halation),
            clarity: rebase(s.clarity, fromBaseline.clarity, toBaseline.clarity),
            texture: rebase(s.texture, fromBaseline.texture, toBaseline.texture),
            hdrEnabled: s.hdrEnabled,
            hdrIntensity: rebase(
                s.hdrIntensity, fromBaseline.hdrIntensity, toBaseline.hdrIntensity),
            blackAndWhiteEnabled: s.blackAndWhiteEnabled,
            vignetteIntensity: rebase(
                s.vignetteIntensity, fromBaseline.vignetteIntensity, toBaseline.vignetteIntensity),
            vignetteMidpoint: rebase(
                s.vignetteMidpoint, fromBaseline.vignetteMidpoint, toBaseline.vignetteMidpoint),
            vignetteRoundness: rebase(
                s.vignetteRoundness, fromBaseline.vignetteRoundness, toBaseline.vignetteRoundness),
            vignetteFeather: rebase(
                s.vignetteFeather, fromBaseline.vignetteFeather, toBaseline.vignetteFeather),
            vignetteHighlightPriority: rebase(
                s.vignetteHighlightPriority, fromBaseline.vignetteHighlightPriority,
                toBaseline.vignetteHighlightPriority),
            grainNoiseMode: s.grainNoiseMode,
            grainIntensity: rebase(
                s.grainIntensity, fromBaseline.grainIntensity, toBaseline.grainIntensity),
            grainSize: rebase(s.grainSize, fromBaseline.grainSize, toBaseline.grainSize),
            grainRoughness: rebase(
                s.grainRoughness, fromBaseline.grainRoughness, toBaseline.grainRoughness),
            grainColorAmount: rebase(
                s.grainColorAmount, fromBaseline.grainColorAmount, toBaseline.grainColorAmount),
            grainLuminanceBias: rebase(
                s.grainLuminanceBias, fromBaseline.grainLuminanceBias, toBaseline.grainLuminanceBias
            ),
            chromaticAberrationIntensity: rebase(
                s.chromaticAberrationIntensity, fromBaseline.chromaticAberrationIntensity,
                toBaseline.chromaticAberrationIntensity),
            chromaticAberrationRedShift: rebase(
                s.chromaticAberrationRedShift, fromBaseline.chromaticAberrationRedShift,
                toBaseline.chromaticAberrationRedShift),
            chromaticAberrationBlueShift: rebase(
                s.chromaticAberrationBlueShift, fromBaseline.chromaticAberrationBlueShift,
                toBaseline.chromaticAberrationBlueShift),
            // Film / optics / depth / stylistic / frame primitives and the
            // tone-curve / HSL data copy absolute. Their "baseline" is a
            // photo-independent default (effects off), so re-anchoring a
            // delta is a no-op — and their difference (a bool/enum/SIMD/seed,
            // or an absolute stylistic amount) has no arithmetic meaning.
            anamorphicEnabled: s.anamorphicEnabled,
            anamorphic: s.anamorphic,
            anamorphicStreakRatio: s.anamorphicStreakRatio,
            anamorphicTint: s.anamorphicTint,
            lightLeaksEnabled: s.lightLeaksEnabled,
            lightLeaksIntensity: s.lightLeaksIntensity,
            lightLeaksEdge: s.lightLeaksEdge,
            lightLeaksColor: s.lightLeaksColor,
            lightLeaksFalloff: s.lightLeaksFalloff,
            lightLeaksNoiseScale: s.lightLeaksNoiseScale,
            lightLeaksSeed: s.lightLeaksSeed,
            petzvalSwirlEnabled: s.petzvalSwirlEnabled,
            petzvalSwirl: s.petzvalSwirl,
            petzvalSwirlStrength: s.petzvalSwirlStrength,
            petzvalFocusRadius: s.petzvalFocusRadius,
            petzvalBokehSize: s.petzvalBokehSize,
            dustHairScratchesEnabled: s.dustHairScratchesEnabled,
            dustHairScratches: s.dustHairScratches,
            dustDensity: s.dustDensity,
            hairCount: s.hairCount,
            scratchCount: s.scratchCount,
            artifactPolarity: s.artifactPolarity,
            dustHairScratchesSeed: s.dustHairScratchesSeed,
            crossProcessEnabled: s.crossProcessEnabled,
            crossProcess: s.crossProcess,
            crossProcessShadowBias: s.crossProcessShadowBias,
            crossProcessHighlightBias: s.crossProcessHighlightBias,
            crossProcessSaturationBoost: s.crossProcessSaturationBoost,
            crossProcessContrastBoost: s.crossProcessContrastBoost,
            shoulderRolloffEnabled: s.shoulderRolloffEnabled,
            shoulderRolloff: s.shoulderRolloff,
            shoulderKneePoint: s.shoulderKneePoint,
            shoulderStrength: s.shoulderStrength,
            shoulderWarmth: s.shoulderWarmth,
            veilingGlareEnabled: s.veilingGlareEnabled,
            veilingGlare: s.veilingGlare,
            veilingGlareBlurRatio: s.veilingGlareBlurRatio,
            veilingGlareTint: s.veilingGlareTint,
            veilingGlareContrastReduction: s.veilingGlareContrastReduction,
            quickBokehEnabled: s.quickBokehEnabled,
            quickBokeh: s.quickBokeh,
            quickBokehAperture: s.quickBokehAperture,
            quickBokehFocusPoint: s.quickBokehFocusPoint,
            quickBokehUseDepth: s.quickBokehUseDepth,
            apertureEnabled: s.apertureEnabled,
            aperture: s.aperture,
            apertureValue: s.apertureValue,
            apertureFocusDisparity: s.apertureFocusDisparity,
            apertureTransitionRange: s.apertureTransitionRange,
            apertureShape: s.apertureShape,
            apertureHighlightBoost: s.apertureHighlightBoost,
            apertureSwirlAmount: s.apertureSwirlAmount,
            apertureUseDepth: s.apertureUseDepth,
            subjectIsolationEnabled: s.subjectIsolationEnabled,
            subjectIsolation: s.subjectIsolation,
            subjectIsolationSubjectSat: s.subjectIsolationSubjectSat,
            subjectIsolationBackgroundSat: s.subjectIsolationBackgroundSat,
            subjectIsolationSubjectExp: s.subjectIsolationSubjectExp,
            subjectIsolationBackgroundExp: s.subjectIsolationBackgroundExp,
            subjectIsolationSubjectHue: s.subjectIsolationSubjectHue,
            subjectIsolationBackgroundHue: s.subjectIsolationBackgroundHue,
            subjectIsolationFeather: s.subjectIsolationFeather,
            subjectIsolationInvert: s.subjectIsolationInvert,
            subjectIsolationUseDepth: s.subjectIsolationUseDepth,
            depthAtmosphereEnabled: s.depthAtmosphereEnabled,
            depthAtmosphere: s.depthAtmosphere,
            depthAtmosphereDensity: s.depthAtmosphereDensity,
            depthAtmosphereHazeColor: s.depthAtmosphereHazeColor,
            depthAtmosphereNearDisparity: s.depthAtmosphereNearDisparity,
            depthAtmosphereFarDisparity: s.depthAtmosphereFarDisparity,
            depthAtmosphereUseDepth: s.depthAtmosphereUseDepth,
            tiltShiftEnabled: s.tiltShiftEnabled,
            tiltShift: s.tiltShift,
            tiltShiftFocusBandY: s.tiltShiftFocusBandY,
            tiltShiftBandWidth: s.tiltShiftBandWidth,
            tiltShiftTransitionWidth: s.tiltShiftTransitionWidth,
            tiltShiftTiltAngle: s.tiltShiftTiltAngle,
            tiltShiftMaxBlurRadius: s.tiltShiftMaxBlurRadius,
            tiltShiftUseDepth: s.tiltShiftUseDepth,
            tiltShiftDepthBlendStrength: s.tiltShiftDepthBlendStrength,
            tiltShiftFocusDisparity: s.tiltShiftFocusDisparity,
            tiltShiftDepthTransitionRange: s.tiltShiftDepthTransitionRange,
            halationUseDepth: s.halationUseDepth,
            halationDepthGateMin: s.halationDepthGateMin,
            halationDepthGateMax: s.halationDepthGateMax,
            halationDepthFeather: s.halationDepthFeather,
            grainUseDepth: s.grainUseDepth,
            grainFocusDisparity: s.grainFocusDisparity,
            grainFocusGrainScale: s.grainFocusGrainScale,
            grainDefocusGrainScale: s.grainDefocusGrainScale,
            chromaticAberrationUseDepth: s.chromaticAberrationUseDepth,
            chromaticAberrationFocusDisparity: s.chromaticAberrationFocusDisparity,
            chromaticAberrationOutOfFocusBoost: s.chromaticAberrationOutOfFocusBoost,
            sabattierEnabled: s.sabattierEnabled,
            sabattier: s.sabattier,
            sabattierReverseThreshold: s.sabattierReverseThreshold,
            sabattierReverseStrength: s.sabattierReverseStrength,
            sabattierEdgeThreshold: s.sabattierEdgeThreshold,
            sabattierEdgeBoost: s.sabattierEdgeBoost,
            reticulationEnabled: s.reticulationEnabled,
            reticulation: s.reticulation,
            reticulationCellSize: s.reticulationCellSize,
            reticulationEdgeWidth: s.reticulationEdgeWidth,
            reticulationBumpStrength: s.reticulationBumpStrength,
            reticulationDarkAmount: s.reticulationDarkAmount,
            reticulationSeed: s.reticulationSeed,
            newtonRingsEnabled: s.newtonRingsEnabled,
            newtonRings: s.newtonRings,
            newtonRingsCenterX: s.newtonRingsCenterX,
            newtonRingsCenterY: s.newtonRingsCenterY,
            newtonRingsSpacing: s.newtonRingsSpacing,
            newtonRingsStrength: s.newtonRingsStrength,
            newtonRingsFlatRegionSensitivity: s.newtonRingsFlatRegionSensitivity,
            irAerochromeEnabled: s.irAerochromeEnabled,
            irAerochrome: s.irAerochrome,
            irAerochromeFoliageStrength: s.irAerochromeFoliageStrength,
            irAerochromeSkyStrength: s.irAerochromeSkyStrength,
            irAerochromeSkinStrength: s.irAerochromeSkinStrength,
            irAerochromeFoliageDetectThreshold: s.irAerochromeFoliageDetectThreshold,
            polaroidBorderEnabled: s.polaroidBorderEnabled,
            polaroidBorderAgedness: s.polaroidBorderAgedness,
            sprocketHoleEnabled: s.sprocketHoleEnabled,
            sprocketHoleIntensity: s.sprocketHoleIntensity,
            toneCurve: s.toneCurve,
            hslAdjustments: s.hslAdjustments,
            hslImplementation: s.hslImplementation,
            enabledMask: s.enabledMask
        )
        return PhotoEdit(snapshot: newSnapshot)
    }
}
