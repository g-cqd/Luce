import Foundation
import Synchronization

/// A frozen, value-type snapshot of all editing parameters at a point in time.
///
/// `EditSnapshot` is the unit of work for the processing queue. When any parameter
/// changes in `EditParameters`, a new snapshot is created and enqueued. Because it's
/// a value type conforming to `Sendable` and `Equatable`, it can be safely passed
/// across concurrency boundaries and compared to detect no-ops.
nonisolated struct EditSnapshot: Sendable, Equatable, Codable {
    // MARK: - Parameter Mask (F4 — per-slider enable/bypass)

    /// Bitmask indicating which modifiable parameters are currently.
    ///
    /// "active" (bit set) vs. "bypassed" (bit clear). Effects substitute
    /// the neutral value for any bit that is clear, so a bypassed slider
    /// renders identically to the same slider at its baseline while
    /// retaining its stored value for later re-activation.
    ///
    /// Default is `.all` — every bit set — so snapshots constructed by
    /// older callers or decoded from older persisted data behave exactly
    /// as they did before this type existed.
    struct ParameterMask: OptionSet, Sendable, Equatable, Codable {
        let rawValue: UInt64

        // RAW develop sliders (CIRAWFilter pre-demosaic)
        static let rawExposure = ParameterMask(rawValue: 1 << 0)
        static let rawTemperature = ParameterMask(rawValue: 1 << 1)
        static let rawTint = ParameterMask(rawValue: 1 << 2)
        static let rawNoiseReduction = ParameterMask(rawValue: 1 << 3)
        static let rawColorNoiseReduction = ParameterMask(rawValue: 1 << 4)
        static let rawSharpness = ParameterMask(rawValue: 1 << 5)
        static let rawDetail = ParameterMask(rawValue: 1 << 6)
        static let rawLocalToneMap = ParameterMask(rawValue: 1 << 7)
        static let rawBoostAmount = ParameterMask(rawValue: 1 << 8)
        static let rawBoostShadowAmount = ParameterMask(rawValue: 1 << 9)
        static let rawShadowBias = ParameterMask(rawValue: 1 << 10)
        static let rawContrast = ParameterMask(rawValue: 1 << 11)
        static let rawEDRAmount = ParameterMask(rawValue: 1 << 12)
        static let rawMoireReduction = ParameterMask(rawValue: 1 << 13)

        // Post-process tone (Metal pipeline)
        static let exposure = ParameterMask(rawValue: 1 << 14)
        static let brightness = ParameterMask(rawValue: 1 << 15)
        static let highlights = ParameterMask(rawValue: 1 << 16)
        static let shadows = ParameterMask(rawValue: 1 << 17)
        static let temperature = ParameterMask(rawValue: 1 << 18)
        static let tint = ParameterMask(rawValue: 1 << 19)
        static let whites = ParameterMask(rawValue: 1 << 20)
        static let blacks = ParameterMask(rawValue: 1 << 21)
        static let contrast = ParameterMask(rawValue: 1 << 22)
        static let saturation = ParameterMask(rawValue: 1 << 23)
        static let vibrance = ParameterMask(rawValue: 1 << 24)

        // Effects (sliders — the effect-enable booleans are separate toggles)
        static let halation = ParameterMask(rawValue: 1 << 25)
        static let clarity = ParameterMask(rawValue: 1 << 26)
        static let texture = ParameterMask(rawValue: 1 << 27)
        static let hdrIntensity = ParameterMask(rawValue: 1 << 28)

        // Vignette
        static let vignetteIntensity = ParameterMask(rawValue: 1 << 29)
        static let vignetteMidpoint = ParameterMask(rawValue: 1 << 30)
        static let vignetteRoundness = ParameterMask(rawValue: 1 << 31)
        static let vignetteFeather = ParameterMask(rawValue: 1 << 32)
        static let vignetteHighlightPriority = ParameterMask(rawValue: 1 << 33)

        // Grain
        static let grainIntensity = ParameterMask(rawValue: 1 << 34)
        static let grainSize = ParameterMask(rawValue: 1 << 35)
        static let grainRoughness = ParameterMask(rawValue: 1 << 36)
        static let grainColorAmount = ParameterMask(rawValue: 1 << 37)
        static let grainLuminanceBias = ParameterMask(rawValue: 1 << 38)

        // Chromatic aberration
        static let chromaticAberrationIntensity = ParameterMask(rawValue: 1 << 39)
        static let chromaticAberrationRedShift = ParameterMask(rawValue: 1 << 40)
        static let chromaticAberrationBlueShift = ParameterMask(rawValue: 1 << 41)

        // Non-slider gates (boolean toggles + enum). These bits are not
        // consulted by `masked()` — effects read the underlying booleans
        // directly — but they participate in the preset `includedMask`
        // so a user saving a preset can choose to include or exclude
        // effect-enable toggles alongside their associated sliders.
        static let halationEnabled = ParameterMask(rawValue: 1 << 42)
        static let hdrEnabled = ParameterMask(rawValue: 1 << 43)
        static let blackAndWhiteEnabled = ParameterMask(rawValue: 1 << 44)
        static let rawTemperatureEnabled = ParameterMask(rawValue: 1 << 45)
        static let proRAWEnabled = ParameterMask(rawValue: 1 << 46)
        static let rawLensCorrectionEnabled = ParameterMask(rawValue: 1 << 47)
        static let rawGamutMappingEnabled = ParameterMask(rawValue: 1 << 48)
        static let rawHighlightRecoveryEnabled = ParameterMask(rawValue: 1 << 49)
        static let grainNoiseMode = ParameterMask(rawValue: 1 << 50)

        // Tone curve & Color Mix (new fields land their entire data
        // payload behind a single mask bit each, because the curve /
        // HSL data has its own internal identity helpers).
        static let toneCurve = ParameterMask(rawValue: 1 << 51)
        static let hslAdjustments = ParameterMask(rawValue: 1 << 52)

        /// All parameter bits set — the default for new snapshots.
        ///
        /// Using
        /// `~0` rather than an explicit union so newly-introduced bits
        /// are automatically enabled without touching this constant.
        static let all = ParameterMask(rawValue: ~UInt64(0))
    }

    // MARK: - Source Metadata

    let sourceTemperature: Float
    let sourceHasHDRData: Bool

    // MARK: - RAW Development (CIRAWFilter, pre-demosaicing)

    let rawExposure: Float
    let rawTemperatureEnabled: Bool
    let rawTemperature: Float
    let rawTint: Float
    let rawNoiseReduction: Float
    let rawColorNoiseReduction: Float
    let rawSharpness: Float
    let rawDetail: Float
    let rawLocalToneMap: Float
    let rawBoostAmount: Float
    let rawBoostShadowAmount: Float
    let rawShadowBias: Float
    let rawContrast: Float
    let rawEDRAmount: Float
    let rawMoireReduction: Float
    let rawLensCorrectionEnabled: Bool
    let rawGamutMappingEnabled: Bool
    let rawHighlightRecoveryEnabled: Bool

    // MARK: - Post-Process Tone (Metal pipeline)

    let proRAWEnabled: Bool
    let exposure: Float
    let brightness: Float
    let highlights: Float
    let shadows: Float
    let temperature: Float
    let tint: Float
    let whites: Float
    let blacks: Float
    let contrast: Float
    let saturation: Float
    let vibrance: Float

    // MARK: - Effects

    let halationEnabled: Bool
    let halation: Float
    let clarity: Float
    let texture: Float
    /// `var` (not `let`) so callers can override on a local copy before.
    ///
    /// enqueuing — currently used by the global "Disable HDR rendering"
    /// app setting in `EditorPresenter.enqueueCurrentSnapshot()`. Snapshots
    /// are still passed by value, so consumers see an immutable copy.
    var hdrEnabled: Bool
    let hdrIntensity: Float
    let blackAndWhiteEnabled: Bool

    // MARK: - Vignette

    let vignetteIntensity: Float
    let vignetteMidpoint: Float
    let vignetteRoundness: Float
    let vignetteFeather: Float
    let vignetteHighlightPriority: Float

    // MARK: - Grain

    let grainNoiseMode: GrainNoiseMode
    let grainIntensity: Float
    let grainSize: Float
    let grainRoughness: Float
    let grainColorAmount: Float
    let grainLuminanceBias: Float

    // MARK: - Chromatic Aberration

    let chromaticAberrationIntensity: Float
    let chromaticAberrationRedShift: Float
    let chromaticAberrationBlueShift: Float

    // MARK: - Tone curve & Color Mix

    /// Composite + per-channel tone curve.
    ///
    /// Identity = a linear 0→1 ramp
    /// per channel; `ToneCurveEffect.isActive` short-circuits when
    /// `toneCurve.isIdentity` so the pipeline pays nothing until the
    /// user actually touches the curve.
    let toneCurve: ToneCurveData

    /// Per-band HSL adjustments (8 bands × {hue, saturation, luminance}).
    ///
    /// Identity = every band at zero; `HSLEffect.isActive` short-circuits
    /// on `hslAdjustments.isIdentity`.
    let hslAdjustments: HSLAdjustments

    /// Which `HSLEffect` rendering strategy this snapshot dispatches.
    ///
    /// through. Captured from `AppSettings.hslImplementation` at
    /// enqueue time so the pipeline stays deterministic across the
    /// life of a single render. Changes take effect on the next
    /// `enqueueCurrentSnapshot()`.
    var hslImplementation: HSLImplementation

    // MARK: - Enable Mask

    /// Which parameters are currently active.
    ///
    /// Bits not in this mask are
    /// treated as bypassed by effects — they render as if the slider were
    /// at its baseline/neutral value even though the stored slider value
    /// is preserved.
    let enabledMask: ParameterMask

    // MARK: - Initialization

    /// Captures the current state of an `EditParameters` instance.
    @MainActor
    init(from parameters: EditParameters) {
        self.sourceTemperature = parameters.sourceTemperature
        self.sourceHasHDRData = parameters.sourceHasHDRData
        self.rawExposure = parameters.rawExposure
        self.rawTemperatureEnabled = parameters.rawTemperatureEnabled
        self.rawTemperature = parameters.rawTemperature
        self.rawTint = parameters.rawTint
        self.rawNoiseReduction = parameters.rawNoiseReduction
        self.rawColorNoiseReduction = parameters.rawColorNoiseReduction
        self.rawSharpness = parameters.rawSharpness
        self.rawDetail = parameters.rawDetail
        self.rawLocalToneMap = parameters.rawLocalToneMap
        self.rawBoostAmount = parameters.rawBoostAmount
        self.rawBoostShadowAmount = parameters.rawBoostShadowAmount
        self.rawShadowBias = parameters.rawShadowBias
        self.rawContrast = parameters.rawContrast
        self.rawEDRAmount = parameters.rawEDRAmount
        self.rawMoireReduction = parameters.rawMoireReduction
        self.rawLensCorrectionEnabled = parameters.rawLensCorrectionEnabled
        self.rawGamutMappingEnabled = parameters.rawGamutMappingEnabled
        self.rawHighlightRecoveryEnabled = parameters.rawHighlightRecoveryEnabled
        self.proRAWEnabled = parameters.proRAWEnabled
        self.exposure = parameters.exposure
        self.brightness = parameters.brightness
        self.highlights = parameters.highlights
        self.shadows = parameters.shadows
        self.temperature = parameters.temperature
        self.tint = parameters.tint
        self.whites = parameters.whites
        self.blacks = parameters.blacks
        self.contrast = parameters.contrast
        self.saturation = parameters.saturation
        self.vibrance = parameters.vibrance
        self.halationEnabled = parameters.halationEnabled
        self.halation = parameters.halation
        self.clarity = parameters.clarity
        self.texture = parameters.texture
        self.hdrEnabled = parameters.hdrEnabled
        self.hdrIntensity = parameters.hdrIntensity
        self.blackAndWhiteEnabled = parameters.blackAndWhiteEnabled
        self.vignetteIntensity = parameters.vignetteIntensity
        self.vignetteMidpoint = parameters.vignetteMidpoint
        self.vignetteRoundness = parameters.vignetteRoundness
        self.vignetteFeather = parameters.vignetteFeather
        self.vignetteHighlightPriority = parameters.vignetteHighlightPriority
        self.grainNoiseMode = parameters.grainNoiseMode
        self.grainIntensity = parameters.grainIntensity
        self.grainSize = parameters.grainSize
        self.grainRoughness = parameters.grainRoughness
        self.grainColorAmount = parameters.grainColorAmount
        self.grainLuminanceBias = parameters.grainLuminanceBias
        self.chromaticAberrationIntensity = parameters.chromaticAberrationIntensity
        self.chromaticAberrationRedShift = parameters.chromaticAberrationRedShift
        self.chromaticAberrationBlueShift = parameters.chromaticAberrationBlueShift
        self.toneCurve = parameters.toneCurve
        self.hslAdjustments = parameters.hslAdjustments
        // `hslImplementation` is an app-wide setting, not a per-photo
        // parameter — populated by `EditorSession.enqueueCurrentSnapshot`
        // when building the live snapshot it hands to the pipeline.
        // The parameters-only init keeps `.colorCube` as a safe default.
        self.hslImplementation = .colorCube
        self.enabledMask = parameters.enabledMask
    }

    /// Default snapshot with all parameters at their initial values.
    static let identity = EditSnapshot()

    /// Memberwise initializer for testing and static construction.
    init(
        sourceTemperature: Float = 6500,
        sourceHasHDRData: Bool = false,
        rawExposure: Float = 0,
        rawTemperatureEnabled: Bool = false,
        rawTemperature: Float = 6500,
        rawTint: Float = 0,
        rawNoiseReduction: Float = 0.5,
        rawColorNoiseReduction: Float = 0.5,
        rawSharpness: Float = 0.5,
        rawDetail: Float = 0,
        rawLocalToneMap: Float = 0.5,
        rawBoostAmount: Float = 1.0,
        rawBoostShadowAmount: Float = 1.0,
        rawShadowBias: Float = 0,
        rawContrast: Float = 0.5,
        rawEDRAmount: Float = 0,
        rawMoireReduction: Float = 0,
        rawLensCorrectionEnabled: Bool = true,
        rawGamutMappingEnabled: Bool = true,
        rawHighlightRecoveryEnabled: Bool = false,
        proRAWEnabled: Bool = true,
        exposure: Float = 0,
        brightness: Float = 0,
        highlights: Float = 0,
        shadows: Float = 0,
        temperature: Float = 6500,
        tint: Float = 0,
        whites: Float = 0,
        blacks: Float = 0,
        contrast: Float = 0,
        saturation: Float = 0,
        vibrance: Float = 0,
        halationEnabled: Bool = false,
        halation: Float = 0.3,
        clarity: Float = 0,
        texture: Float = 0,
        hdrEnabled: Bool = false,
        hdrIntensity: Float = 0.5,
        blackAndWhiteEnabled: Bool = false,
        vignetteIntensity: Float = 0,
        vignetteMidpoint: Float = 0.5,
        vignetteRoundness: Float = 0,
        vignetteFeather: Float = 0.5,
        vignetteHighlightPriority: Float = 0,
        grainNoiseMode: GrainNoiseMode = .organic,
        grainIntensity: Float = 0,
        grainSize: Float = 0.35,
        grainRoughness: Float = 0.3,
        grainColorAmount: Float = 0.2,
        grainLuminanceBias: Float = 0.5,
        chromaticAberrationIntensity: Float = 0,
        chromaticAberrationRedShift: Float = 0.5,
        chromaticAberrationBlueShift: Float = -0.5,
        toneCurve: ToneCurveData = .identity,
        hslAdjustments: HSLAdjustments = .identity,
        hslImplementation: HSLImplementation = .colorCube,
        enabledMask: ParameterMask = .all
    ) {
        self.sourceTemperature = sourceTemperature
        self.sourceHasHDRData = sourceHasHDRData
        self.rawExposure = rawExposure
        self.rawTemperatureEnabled = rawTemperatureEnabled
        self.rawTemperature = rawTemperature
        self.rawTint = rawTint
        self.rawNoiseReduction = rawNoiseReduction
        self.rawColorNoiseReduction = rawColorNoiseReduction
        self.rawSharpness = rawSharpness
        self.rawDetail = rawDetail
        self.rawLocalToneMap = rawLocalToneMap
        self.rawBoostAmount = rawBoostAmount
        self.rawBoostShadowAmount = rawBoostShadowAmount
        self.rawShadowBias = rawShadowBias
        self.rawContrast = rawContrast
        self.rawEDRAmount = rawEDRAmount
        self.rawMoireReduction = rawMoireReduction
        self.rawLensCorrectionEnabled = rawLensCorrectionEnabled
        self.rawGamutMappingEnabled = rawGamutMappingEnabled
        self.rawHighlightRecoveryEnabled = rawHighlightRecoveryEnabled
        self.proRAWEnabled = proRAWEnabled
        self.exposure = exposure
        self.brightness = brightness
        self.highlights = highlights
        self.shadows = shadows
        self.temperature = temperature
        self.tint = tint
        self.whites = whites
        self.blacks = blacks
        self.contrast = contrast
        self.saturation = saturation
        self.vibrance = vibrance
        self.halationEnabled = halationEnabled
        self.halation = halation
        self.clarity = clarity
        self.texture = texture
        self.hdrEnabled = hdrEnabled
        self.hdrIntensity = hdrIntensity
        self.blackAndWhiteEnabled = blackAndWhiteEnabled
        self.vignetteIntensity = vignetteIntensity
        self.vignetteMidpoint = vignetteMidpoint
        self.vignetteRoundness = vignetteRoundness
        self.vignetteFeather = vignetteFeather
        self.vignetteHighlightPriority = vignetteHighlightPriority
        self.grainNoiseMode = grainNoiseMode
        self.grainIntensity = grainIntensity
        self.grainSize = grainSize
        self.grainRoughness = grainRoughness
        self.grainColorAmount = grainColorAmount
        self.grainLuminanceBias = grainLuminanceBias
        self.chromaticAberrationIntensity = chromaticAberrationIntensity
        self.chromaticAberrationRedShift = chromaticAberrationRedShift
        self.chromaticAberrationBlueShift = chromaticAberrationBlueShift
        self.toneCurve = toneCurve
        self.hslAdjustments = hslAdjustments
        self.hslImplementation = hslImplementation
        self.enabledMask = enabledMask
    }

    // MARK: - Enable-Mask Application

    /// Returns a snapshot where every parameter whose bit is **clear** in.
    ///
    /// `enabledMask` has been replaced by its neutral value — the value
    /// that makes the corresponding effect a no-op. Effects remain
    /// mask-agnostic: they consume the masked snapshot as if nothing had
    /// been bypassed, and their `isActive` short-circuits naturally fall
    /// into place (e.g. vignetteIntensity→0 deactivates VignetteEffect).
    ///
    /// The returned snapshot's `enabledMask` is reset to `.all` so that
    /// downstream deduplication compares *effective* snapshots — toggling
    /// bypass on a slider already at its neutral value produces no render
    /// churn.
    ///
    /// Fast-path: if no bits are clear, returns `self`.
    nonisolated func masked() -> EditSnapshot {
        if enabledMask == .all { return self }

        let m = enabledMask
        func keep<T>(_ bit: ParameterMask, _ value: T, neutral: T) -> T {
            m.contains(bit) ? value : neutral
        }

        return EditSnapshot(
            sourceTemperature: sourceTemperature,
            sourceHasHDRData: sourceHasHDRData,
            // RAW develop — neutrals mirror EditParameters.default*.
            rawExposure: keep(.rawExposure, rawExposure, neutral: 0),
            rawTemperatureEnabled: rawTemperatureEnabled,
            rawTemperature: keep(.rawTemperature, rawTemperature, neutral: 6500),
            rawTint: keep(.rawTint, rawTint, neutral: 0),
            rawNoiseReduction: keep(.rawNoiseReduction, rawNoiseReduction, neutral: 0.5),
            rawColorNoiseReduction: keep(
                .rawColorNoiseReduction, rawColorNoiseReduction, neutral: 0.5),
            rawSharpness: keep(.rawSharpness, rawSharpness, neutral: 0.5),
            rawDetail: keep(.rawDetail, rawDetail, neutral: 0),
            rawLocalToneMap: keep(.rawLocalToneMap, rawLocalToneMap, neutral: 0.5),
            rawBoostAmount: keep(.rawBoostAmount, rawBoostAmount, neutral: 1.0),
            rawBoostShadowAmount: keep(.rawBoostShadowAmount, rawBoostShadowAmount, neutral: 1.0),
            rawShadowBias: keep(.rawShadowBias, rawShadowBias, neutral: 0),
            rawContrast: keep(.rawContrast, rawContrast, neutral: 0.5),
            rawEDRAmount: keep(.rawEDRAmount, rawEDRAmount, neutral: 0),
            rawMoireReduction: keep(.rawMoireReduction, rawMoireReduction, neutral: 0),
            rawLensCorrectionEnabled: rawLensCorrectionEnabled,
            rawGamutMappingEnabled: rawGamutMappingEnabled,
            rawHighlightRecoveryEnabled: rawHighlightRecoveryEnabled,
            proRAWEnabled: proRAWEnabled,
            // Post-process tone. Temperature's neutral is the source WB
            // (not 6500) — that's what makes TemperatureEffect.isActive
            // return false.
            exposure: keep(.exposure, exposure, neutral: 0),
            brightness: keep(.brightness, brightness, neutral: 0),
            highlights: keep(.highlights, highlights, neutral: 0),
            shadows: keep(.shadows, shadows, neutral: 0),
            temperature: keep(.temperature, temperature, neutral: sourceTemperature),
            tint: keep(.tint, tint, neutral: 0),
            whites: keep(.whites, whites, neutral: 0),
            blacks: keep(.blacks, blacks, neutral: 0),
            contrast: keep(.contrast, contrast, neutral: 0),
            saturation: keep(.saturation, saturation, neutral: 0),
            vibrance: keep(.vibrance, vibrance, neutral: 0),
            halationEnabled: halationEnabled,
            halation: keep(.halation, halation, neutral: 0),
            clarity: keep(.clarity, clarity, neutral: 0),
            texture: keep(.texture, texture, neutral: 0),
            hdrEnabled: hdrEnabled,
            hdrIntensity: keep(.hdrIntensity, hdrIntensity, neutral: 0),
            blackAndWhiteEnabled: blackAndWhiteEnabled,
            vignetteIntensity: keep(.vignetteIntensity, vignetteIntensity, neutral: 0),
            vignetteMidpoint: keep(.vignetteMidpoint, vignetteMidpoint, neutral: 0.5),
            vignetteRoundness: keep(.vignetteRoundness, vignetteRoundness, neutral: 0),
            vignetteFeather: keep(.vignetteFeather, vignetteFeather, neutral: 0.5),
            vignetteHighlightPriority: keep(
                .vignetteHighlightPriority, vignetteHighlightPriority, neutral: 0),
            grainNoiseMode: grainNoiseMode,
            grainIntensity: keep(.grainIntensity, grainIntensity, neutral: 0),
            grainSize: keep(.grainSize, grainSize, neutral: 0.35),
            grainRoughness: keep(.grainRoughness, grainRoughness, neutral: 0.3),
            grainColorAmount: keep(.grainColorAmount, grainColorAmount, neutral: 0.2),
            grainLuminanceBias: keep(.grainLuminanceBias, grainLuminanceBias, neutral: 0.5),
            chromaticAberrationIntensity: keep(
                .chromaticAberrationIntensity, chromaticAberrationIntensity, neutral: 0),
            chromaticAberrationRedShift: keep(
                .chromaticAberrationRedShift, chromaticAberrationRedShift, neutral: 0.5),
            chromaticAberrationBlueShift: keep(
                .chromaticAberrationBlueShift, chromaticAberrationBlueShift, neutral: -0.5),
            toneCurve: keep(.toneCurve, toneCurve, neutral: .identity),
            hslAdjustments: keep(.hslAdjustments, hslAdjustments, neutral: .identity),
            hslImplementation: hslImplementation,
            enabledMask: .all
        )
    }

    // MARK: - Codable (forward-compatible decoding)

    /// Decodes with defaults for any missing keys, so snapshots persisted by
    /// older app versions (before new fields were added) still load correctly.
    init(from decoder: Decoder) throws {
        let d = Self.identity
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceTemperature =
            try c.decodeIfPresent(Float.self, forKey: .sourceTemperature) ?? d.sourceTemperature
        sourceHasHDRData =
            try c.decodeIfPresent(Bool.self, forKey: .sourceHasHDRData) ?? d.sourceHasHDRData
        rawExposure = try c.decodeIfPresent(Float.self, forKey: .rawExposure) ?? d.rawExposure
        rawTemperatureEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .rawTemperatureEnabled)
            ?? d.rawTemperatureEnabled
        rawTemperature =
            try c.decodeIfPresent(Float.self, forKey: .rawTemperature) ?? d.rawTemperature
        rawTint = try c.decodeIfPresent(Float.self, forKey: .rawTint) ?? d.rawTint
        rawNoiseReduction =
            try c.decodeIfPresent(Float.self, forKey: .rawNoiseReduction) ?? d.rawNoiseReduction
        rawColorNoiseReduction =
            try c.decodeIfPresent(Float.self, forKey: .rawColorNoiseReduction)
            ?? d.rawColorNoiseReduction
        rawSharpness = try c.decodeIfPresent(Float.self, forKey: .rawSharpness) ?? d.rawSharpness
        rawDetail = try c.decodeIfPresent(Float.self, forKey: .rawDetail) ?? d.rawDetail
        rawLocalToneMap =
            try c.decodeIfPresent(Float.self, forKey: .rawLocalToneMap) ?? d.rawLocalToneMap
        rawBoostAmount =
            try c.decodeIfPresent(Float.self, forKey: .rawBoostAmount) ?? d.rawBoostAmount
        rawBoostShadowAmount =
            try c.decodeIfPresent(Float.self, forKey: .rawBoostShadowAmount)
            ?? d.rawBoostShadowAmount
        rawShadowBias = try c.decodeIfPresent(Float.self, forKey: .rawShadowBias) ?? d.rawShadowBias
        rawContrast = try c.decodeIfPresent(Float.self, forKey: .rawContrast) ?? d.rawContrast
        rawEDRAmount = try c.decodeIfPresent(Float.self, forKey: .rawEDRAmount) ?? d.rawEDRAmount
        rawMoireReduction =
            try c.decodeIfPresent(Float.self, forKey: .rawMoireReduction) ?? d.rawMoireReduction
        rawLensCorrectionEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .rawLensCorrectionEnabled)
            ?? d.rawLensCorrectionEnabled
        rawGamutMappingEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .rawGamutMappingEnabled)
            ?? d.rawGamutMappingEnabled
        rawHighlightRecoveryEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .rawHighlightRecoveryEnabled)
            ?? d.rawHighlightRecoveryEnabled
        proRAWEnabled = try c.decodeIfPresent(Bool.self, forKey: .proRAWEnabled) ?? d.proRAWEnabled
        exposure = try c.decodeIfPresent(Float.self, forKey: .exposure) ?? d.exposure
        brightness = try c.decodeIfPresent(Float.self, forKey: .brightness) ?? d.brightness
        highlights = try c.decodeIfPresent(Float.self, forKey: .highlights) ?? d.highlights
        shadows = try c.decodeIfPresent(Float.self, forKey: .shadows) ?? d.shadows
        temperature = try c.decodeIfPresent(Float.self, forKey: .temperature) ?? d.temperature
        tint = try c.decodeIfPresent(Float.self, forKey: .tint) ?? d.tint
        whites = try c.decodeIfPresent(Float.self, forKey: .whites) ?? d.whites
        blacks = try c.decodeIfPresent(Float.self, forKey: .blacks) ?? d.blacks
        contrast = try c.decodeIfPresent(Float.self, forKey: .contrast) ?? d.contrast
        saturation = try c.decodeIfPresent(Float.self, forKey: .saturation) ?? d.saturation
        vibrance = try c.decodeIfPresent(Float.self, forKey: .vibrance) ?? d.vibrance
        halationEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .halationEnabled) ?? d.halationEnabled
        halation = try c.decodeIfPresent(Float.self, forKey: .halation) ?? d.halation
        clarity = try c.decodeIfPresent(Float.self, forKey: .clarity) ?? d.clarity
        texture = try c.decodeIfPresent(Float.self, forKey: .texture) ?? d.texture
        hdrEnabled = try c.decodeIfPresent(Bool.self, forKey: .hdrEnabled) ?? d.hdrEnabled
        hdrIntensity = try c.decodeIfPresent(Float.self, forKey: .hdrIntensity) ?? d.hdrIntensity
        blackAndWhiteEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .blackAndWhiteEnabled)
            ?? d.blackAndWhiteEnabled
        vignetteIntensity =
            try c.decodeIfPresent(Float.self, forKey: .vignetteIntensity) ?? d.vignetteIntensity
        vignetteMidpoint =
            try c.decodeIfPresent(Float.self, forKey: .vignetteMidpoint) ?? d.vignetteMidpoint
        vignetteRoundness =
            try c.decodeIfPresent(Float.self, forKey: .vignetteRoundness) ?? d.vignetteRoundness
        vignetteFeather =
            try c.decodeIfPresent(Float.self, forKey: .vignetteFeather) ?? d.vignetteFeather
        vignetteHighlightPriority =
            try c.decodeIfPresent(Float.self, forKey: .vignetteHighlightPriority)
            ?? d.vignetteHighlightPriority
        grainNoiseMode =
            try c.decodeIfPresent(GrainNoiseMode.self, forKey: .grainNoiseMode) ?? d.grainNoiseMode
        grainIntensity =
            try c.decodeIfPresent(Float.self, forKey: .grainIntensity) ?? d.grainIntensity
        grainSize = try c.decodeIfPresent(Float.self, forKey: .grainSize) ?? d.grainSize
        grainRoughness =
            try c.decodeIfPresent(Float.self, forKey: .grainRoughness) ?? d.grainRoughness
        grainColorAmount =
            try c.decodeIfPresent(Float.self, forKey: .grainColorAmount) ?? d.grainColorAmount
        grainLuminanceBias =
            try c.decodeIfPresent(Float.self, forKey: .grainLuminanceBias) ?? d.grainLuminanceBias
        chromaticAberrationIntensity =
            try c.decodeIfPresent(Float.self, forKey: .chromaticAberrationIntensity)
            ?? d.chromaticAberrationIntensity
        chromaticAberrationRedShift =
            try c.decodeIfPresent(Float.self, forKey: .chromaticAberrationRedShift)
            ?? d.chromaticAberrationRedShift
        chromaticAberrationBlueShift =
            try c.decodeIfPresent(Float.self, forKey: .chromaticAberrationBlueShift)
            ?? d.chromaticAberrationBlueShift
        // Forward-compatible: old JSON blobs (pre-tone-curve / pre-HSL)
        // decode as identity, so a persisted edit from an older build
        // still loads without surprises.
        toneCurve =
            try c.decodeIfPresent(ToneCurveData.self, forKey: .toneCurve) ?? d.toneCurve
        hslAdjustments =
            try c.decodeIfPresent(HSLAdjustments.self, forKey: .hslAdjustments) ?? d.hslAdjustments
        // `hslImplementation` is an app-wide setting, not a per-photo
        // edit. Persisted snapshots default to `.colorCube` regardless
        // of what was set when the snapshot was written; the live
        // value is re-injected at enqueue time.
        hslImplementation =
            try c.decodeIfPresent(HSLImplementation.self, forKey: .hslImplementation)
            ?? d.hslImplementation
        enabledMask =
            try c.decodeIfPresent(ParameterMask.self, forKey: .enabledMask) ?? d.enabledMask
    }
}
