import Foundation
import Synchronization

/// A frozen, value-type snapshot of all editing parameters at a point in time.
///
/// `EditSnapshot` is the unit of work for the processing queue. When any parameter
/// changes in `EditParameters`, a new snapshot is created and enqueued. Because it's
/// a value type conforming to `Sendable` and `Equatable`, it can be safely passed
/// across concurrency boundaries and compared to detect no-ops.
nonisolated struct EditSnapshot: Sendable, Equatable, Codable {
    // MARK: - Parameter Mask

    /// Per-parameter enable/bypass bitmask. A clear bit substitutes the
    /// neutral value at effect time while preserving the stored slider
    /// value for later re-activation.
    ///
    /// `UInt128` rather than `UInt64` to fit the current ~70-bit allocation
    /// with headroom. JSON encodes it as a numeric string (Codable default)
    /// so older preset files — which lack the high bits — decode cleanly
    /// with `0` defaults.
    struct ParameterMask: OptionSet, Sendable, Equatable, Codable {
        let rawValue: UInt128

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

        // Non-slider gates (boolean toggles + enum). `masked()` ignores
        // these — effects read the underlying booleans directly — but
        // they participate in `includedMask` so preset save/apply can
        // include or exclude effect-enable toggles alongside the sliders.
        static let halationEnabled = ParameterMask(rawValue: 1 << 42)
        static let hdrEnabled = ParameterMask(rawValue: 1 << 43)
        static let blackAndWhiteEnabled = ParameterMask(rawValue: 1 << 44)
        static let rawTemperatureEnabled = ParameterMask(rawValue: 1 << 45)
        static let proRAWEnabled = ParameterMask(rawValue: 1 << 46)
        static let rawLensCorrectionEnabled = ParameterMask(rawValue: 1 << 47)
        static let rawGamutMappingEnabled = ParameterMask(rawValue: 1 << 48)
        static let rawHighlightRecoveryEnabled = ParameterMask(rawValue: 1 << 49)
        static let grainNoiseMode = ParameterMask(rawValue: 1 << 50)

        // Tone curve & HSL each get a single bit — the underlying
        // structs have their own identity helpers so per-control-point
        // granularity here would buy nothing.
        static let toneCurve = ParameterMask(rawValue: 1 << 51)
        static let hslAdjustments = ParameterMask(rawValue: 1 << 52)

        // Film/optics primitives. One bit per effect covers its enable
        // toggle, master intensity, and ancillary sliders together —
        // presets include/exclude the whole effect as a unit and
        // `masked()` neutralises the master intensity in a single check.
        // Per-slider aliases below resolve to the same bit so the preset
        // UI can spell out individual parameter names.
        static let anamorphic = ParameterMask(rawValue: 1 << 53)
        static let lightLeaks = ParameterMask(rawValue: 1 << 54)
        static let petzvalSwirl = ParameterMask(rawValue: 1 << 55)
        static let dustHairScratches = ParameterMask(rawValue: 1 << 56)
        static let crossProcess = ParameterMask(rawValue: 1 << 57)
        static let shoulderRolloff = ParameterMask(rawValue: 1 << 58)
        static let veilingGlare = ParameterMask(rawValue: 1 << 59)

        // Per-effect slider aliases.
        static let anamorphicEnabled = ParameterMask.anamorphic
        static let anamorphicStreakRatio = ParameterMask.anamorphic
        static let lightLeaksIntensity = ParameterMask.lightLeaks
        static let lightLeaksEnabled = ParameterMask.lightLeaks
        static let lightLeaksFalloff = ParameterMask.lightLeaks
        static let lightLeaksNoiseScale = ParameterMask.lightLeaks
        static let petzvalSwirlEnabled = ParameterMask.petzvalSwirl
        static let petzvalSwirlStrength = ParameterMask.petzvalSwirl
        static let petzvalFocusRadius = ParameterMask.petzvalSwirl
        static let petzvalBokehSize = ParameterMask.petzvalSwirl
        static let dustHairScratchesEnabled = ParameterMask.dustHairScratches
        static let dustDensity = ParameterMask.dustHairScratches
        static let hairCount = ParameterMask.dustHairScratches
        static let scratchCount = ParameterMask.dustHairScratches
        static let artifactPolarity = ParameterMask.dustHairScratches
        static let crossProcessEnabled = ParameterMask.crossProcess
        static let crossProcessSaturationBoost = ParameterMask.crossProcess
        static let crossProcessContrastBoost = ParameterMask.crossProcess
        static let shoulderRolloffEnabled = ParameterMask.shoulderRolloff
        static let shoulderKneePoint = ParameterMask.shoulderRolloff
        static let shoulderStrength = ParameterMask.shoulderRolloff
        static let shoulderWarmth = ParameterMask.shoulderRolloff
        static let veilingGlareEnabled = ParameterMask.veilingGlare
        static let veilingGlareBlurRatio = ParameterMask.veilingGlare
        static let veilingGlareContrastReduction = ParameterMask.veilingGlare

        // Depth primitives. `QuickBokeh` (CI proof-of-life) and `Aperture`
        // (HDR-correct Metal) share `depthBokeh`: they are alternate
        // implementations of the same concept, the user picks one, and a
        // single preset bit captures whichever is active. The other three
        // depth effects each get a dedicated bit.
        static let depthBokeh = ParameterMask(rawValue: 1 << 60)
        static let subjectIsolation = ParameterMask(rawValue: 1 << 61)
        static let depthAtmosphere = ParameterMask(rawValue: 1 << 62)
        static let tiltShift = ParameterMask(rawValue: 1 << 63)

        // QuickBokeh / Aperture per-slider aliases — both effects share
        // the `depthBokeh` bit by design.
        static let quickBokehEnabled = ParameterMask.depthBokeh
        static let quickBokehIntensity = ParameterMask.depthBokeh
        static let quickBokehAperture = ParameterMask.depthBokeh
        static let apertureEnabled = ParameterMask.depthBokeh
        static let apertureIntensity = ParameterMask.depthBokeh
        static let apertureValue = ParameterMask.depthBokeh
        static let apertureShape = ParameterMask.depthBokeh
        static let apertureHighlightBoost = ParameterMask.depthBokeh
        static let apertureSwirlAmount = ParameterMask.depthBokeh
        // Subject isolation per-slider aliases.
        static let subjectIsolationEnabled = ParameterMask.subjectIsolation
        static let subjectIsolationSubjectSat = ParameterMask.subjectIsolation
        static let subjectIsolationBackgroundSat = ParameterMask.subjectIsolation
        static let subjectIsolationSubjectExp = ParameterMask.subjectIsolation
        static let subjectIsolationBackgroundExp = ParameterMask.subjectIsolation
        static let subjectIsolationSubjectHue = ParameterMask.subjectIsolation
        static let subjectIsolationBackgroundHue = ParameterMask.subjectIsolation
        static let subjectIsolationFeather = ParameterMask.subjectIsolation
        // Depth atmosphere per-slider aliases.
        static let depthAtmosphereEnabled = ParameterMask.depthAtmosphere
        static let depthAtmosphereDensity = ParameterMask.depthAtmosphere
        static let depthAtmosphereHazeColor = ParameterMask.depthAtmosphere
        // Tilt-shift per-slider aliases.
        static let tiltShiftEnabled = ParameterMask.tiltShift
        static let tiltShiftFocusBandY = ParameterMask.tiltShift
        static let tiltShiftBandWidth = ParameterMask.tiltShift
        static let tiltShiftTransitionWidth = ParameterMask.tiltShift
        static let tiltShiftTiltAngle = ParameterMask.tiltShift
        static let tiltShiftMaxBlurRadius = ParameterMask.tiltShift

        // Depth-gating overlays on existing effects. The master sliders
        // (`halation`, `grainIntensity`, `chromaticAberrationIntensity`)
        // already have bits 53/34/39; these dedicated bits let presets
        // toggle the gating concern independently of the master.
        static let halationDepth = ParameterMask(rawValue: 1 << 64)
        static let grainDepth = ParameterMask(rawValue: 1 << 65)
        static let chromaticAberrationDepth = ParameterMask(rawValue: 1 << 66)
        // Stylistic accents — one bit per effect, ancillaries ride along.
        static let sabattier = ParameterMask(rawValue: 1 << 67)
        static let reticulation = ParameterMask(rawValue: 1 << 68)
        static let newtonRings = ParameterMask(rawValue: 1 << 69)
        static let irAerochrome = ParameterMask(rawValue: 1 << 70)
        // Frame primitives. Enable-driven (no master intensity), so the
        // bit gates the enable toggle directly; ancillaries ride along.
        static let polaroidBorder = ParameterMask(rawValue: 1 << 71)
        static let sprocketHole = ParameterMask(rawValue: 1 << 72)

        // Depth-gating per-field aliases.
        static let halationUseDepth = ParameterMask.halationDepth
        static let halationDepthGateMin = ParameterMask.halationDepth
        static let halationDepthGateMax = ParameterMask.halationDepth
        static let halationDepthFeather = ParameterMask.halationDepth
        static let grainUseDepth = ParameterMask.grainDepth
        static let grainFocusDisparity = ParameterMask.grainDepth
        static let grainFocusGrainScale = ParameterMask.grainDepth
        static let grainDefocusGrainScale = ParameterMask.grainDepth
        static let chromaticAberrationUseDepth = ParameterMask.chromaticAberrationDepth
        static let chromaticAberrationFocusDisparity = ParameterMask.chromaticAberrationDepth
        static let chromaticAberrationOutOfFocusBoost = ParameterMask.chromaticAberrationDepth

        // Stylistic-accent per-slider aliases.
        static let sabattierEnabled = ParameterMask.sabattier
        static let sabattierReverseThreshold = ParameterMask.sabattier
        static let sabattierReverseStrength = ParameterMask.sabattier
        static let sabattierEdgeThreshold = ParameterMask.sabattier
        static let sabattierEdgeBoost = ParameterMask.sabattier
        static let reticulationEnabled = ParameterMask.reticulation
        static let reticulationCellSize = ParameterMask.reticulation
        static let reticulationEdgeWidth = ParameterMask.reticulation
        static let reticulationBumpStrength = ParameterMask.reticulation
        static let reticulationDarkAmount = ParameterMask.reticulation
        static let newtonRingsEnabled = ParameterMask.newtonRings
        static let newtonRingsCenterX = ParameterMask.newtonRings
        static let newtonRingsCenterY = ParameterMask.newtonRings
        static let newtonRingsSpacing = ParameterMask.newtonRings
        static let newtonRingsStrength = ParameterMask.newtonRings
        static let newtonRingsFlatRegionSensitivity = ParameterMask.newtonRings
        static let irAerochromeEnabled = ParameterMask.irAerochrome
        static let irAerochromeFoliageStrength = ParameterMask.irAerochrome
        static let irAerochromeSkyStrength = ParameterMask.irAerochrome
        static let irAerochromeSkinStrength = ParameterMask.irAerochrome
        static let irAerochromeFoliageDetectThreshold = ParameterMask.irAerochrome

        // Frame per-field aliases.
        static let polaroidBorderEnabled = ParameterMask.polaroidBorder
        static let polaroidBorderAgedness = ParameterMask.polaroidBorder
        static let sprocketHoleEnabled = ParameterMask.sprocketHole
        static let sprocketHoleIntensity = ParameterMask.sprocketHole

        /// All parameter bits set — the default for new snapshots.
        ///
        /// `~0` rather than an explicit union so newly-introduced bits
        /// are automatically enabled without touching this constant.
        static let all = ParameterMask(rawValue: ~UInt128(0))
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
    /// `var` so the global "Disable HDR rendering" setting can override on
    /// a local copy in `EditorPresenter.enqueueCurrentSnapshot()` before
    /// the snapshot is enqueued. Pass-by-value semantics still apply.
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

    // MARK: - AnamorphicFlare

    let anamorphicEnabled: Bool
    let anamorphic: Float
    let anamorphicStreakRatio: Float
    let anamorphicTint: SIMD3<Float>

    // MARK: - LightLeaks

    let lightLeaksEnabled: Bool
    let lightLeaksIntensity: Float
    let lightLeaksEdge: LightLeakEdge
    let lightLeaksColor: SIMD3<Float>
    let lightLeaksFalloff: Float
    let lightLeaksNoiseScale: Float
    let lightLeaksSeed: UInt32

    // MARK: - PetzvalSwirl

    let petzvalSwirlEnabled: Bool
    let petzvalSwirl: Float
    let petzvalSwirlStrength: Float
    let petzvalFocusRadius: Float
    let petzvalBokehSize: Float

    // MARK: - DustHairScratches

    let dustHairScratchesEnabled: Bool
    let dustHairScratches: Float
    let dustDensity: Float
    let hairCount: Float
    let scratchCount: Float
    let artifactPolarity: Float
    let dustHairScratchesSeed: UInt32

    // MARK: - CrossProcess

    let crossProcessEnabled: Bool
    let crossProcess: Float
    let crossProcessShadowBias: SIMD3<Float>
    let crossProcessHighlightBias: SIMD3<Float>
    let crossProcessSaturationBoost: Float
    let crossProcessContrastBoost: Float

    // MARK: - ShoulderRolloff

    let shoulderRolloffEnabled: Bool
    let shoulderRolloff: Float
    let shoulderKneePoint: Float
    let shoulderStrength: Float
    let shoulderWarmth: Float

    // MARK: - VeilingGlare

    let veilingGlareEnabled: Bool
    let veilingGlare: Float
    let veilingGlareBlurRatio: Float
    let veilingGlareTint: SIMD3<Float>
    let veilingGlareContrastReduction: Float

    // MARK: - QuickBokeh

    let quickBokehEnabled: Bool
    let quickBokeh: Float
    let quickBokehAperture: Float
    let quickBokehFocusPoint: SIMD2<Float>
    let quickBokehUseDepth: Bool

    // MARK: - Aperture

    let apertureEnabled: Bool
    let aperture: Float
    let apertureValue: Float
    let apertureFocusDisparity: Float
    let apertureTransitionRange: Float
    let apertureShape: BokehShape
    let apertureHighlightBoost: Float
    let apertureSwirlAmount: Float
    let apertureUseDepth: Bool

    // MARK: - SubjectIsolation

    let subjectIsolationEnabled: Bool
    let subjectIsolation: Float
    let subjectIsolationSubjectSat: Float
    let subjectIsolationBackgroundSat: Float
    let subjectIsolationSubjectExp: Float
    let subjectIsolationBackgroundExp: Float
    let subjectIsolationSubjectHue: Float
    let subjectIsolationBackgroundHue: Float
    let subjectIsolationFeather: Float
    let subjectIsolationInvert: Float
    let subjectIsolationUseDepth: Bool

    // MARK: - DepthAtmosphere

    let depthAtmosphereEnabled: Bool
    let depthAtmosphere: Float
    let depthAtmosphereDensity: Float
    let depthAtmosphereHazeColor: SIMD3<Float>
    let depthAtmosphereNearDisparity: Float
    let depthAtmosphereFarDisparity: Float
    let depthAtmosphereUseDepth: Bool

    // MARK: - TiltShift

    let tiltShiftEnabled: Bool
    let tiltShift: Float
    let tiltShiftFocusBandY: Float
    let tiltShiftBandWidth: Float
    let tiltShiftTransitionWidth: Float
    let tiltShiftTiltAngle: Float
    let tiltShiftMaxBlurRadius: Float
    let tiltShiftUseDepth: Bool
    let tiltShiftDepthBlendStrength: Float
    let tiltShiftFocusDisparity: Float
    let tiltShiftDepthTransitionRange: Float

    // MARK: - Halation depth gating

    let halationUseDepth: Bool
    let halationDepthGateMin: Float
    let halationDepthGateMax: Float
    let halationDepthFeather: Float

    // MARK: - Grain depth gating

    let grainUseDepth: Bool
    let grainFocusDisparity: Float
    let grainFocusGrainScale: Float
    let grainDefocusGrainScale: Float

    // MARK: - ChromaticAberration depth gating

    let chromaticAberrationUseDepth: Bool
    let chromaticAberrationFocusDisparity: Float
    let chromaticAberrationOutOfFocusBoost: Float

    // MARK: - Sabattier

    let sabattierEnabled: Bool
    let sabattier: Float
    let sabattierReverseThreshold: Float
    let sabattierReverseStrength: Float
    let sabattierEdgeThreshold: Float
    let sabattierEdgeBoost: Float

    // MARK: - Reticulation

    let reticulationEnabled: Bool
    let reticulation: Float
    let reticulationCellSize: Float
    let reticulationEdgeWidth: Float
    let reticulationBumpStrength: Float
    let reticulationDarkAmount: Float
    let reticulationSeed: UInt32

    // MARK: - NewtonRings

    let newtonRingsEnabled: Bool
    let newtonRings: Float
    let newtonRingsCenterX: Float
    let newtonRingsCenterY: Float
    let newtonRingsSpacing: Float
    let newtonRingsStrength: Float
    let newtonRingsFlatRegionSensitivity: Float

    // MARK: - IRAerochrome

    let irAerochromeEnabled: Bool
    let irAerochrome: Float
    let irAerochromeFoliageStrength: Float
    let irAerochromeSkyStrength: Float
    let irAerochromeSkinStrength: Float
    let irAerochromeFoliageDetectThreshold: Float

    // MARK: - Frames

    let polaroidBorderEnabled: Bool
    let polaroidBorderAgedness: Float
    let sprocketHoleEnabled: Bool
    let sprocketHoleIntensity: Float

    // MARK: - Tone curve & Color Mix

    /// Composite + per-channel tone curve. Identity = linear 0→1 ramps;
    /// `ToneCurveEffect.isActive` short-circuits on `isIdentity` so the
    /// pipeline pays nothing until the user touches the curve.
    let toneCurve: ToneCurveData

    /// Per-band HSL adjustments (8 bands × {hue, saturation, luminance}).
    /// Identity = every band at zero; `HSLEffect.isActive` short-circuits
    /// on `isIdentity`.
    let hslAdjustments: HSLAdjustments

    /// `HSLEffect` rendering strategy. Captured from
    /// `AppSettings.hslImplementation` at enqueue time so the pipeline
    /// stays deterministic across a single render. App-wide setting,
    /// not a per-photo edit.
    var hslImplementation: HSLImplementation

    // MARK: - Enable Mask

    /// Bits clear in this mask are bypassed by effects — the slider
    /// renders as if it were at its neutral value while the stored slider
    /// value is preserved for later re-activation.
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
        self.anamorphicEnabled = parameters.anamorphicEnabled
        self.anamorphic = parameters.anamorphic
        self.anamorphicStreakRatio = parameters.anamorphicStreakRatio
        self.anamorphicTint = parameters.anamorphicTint
        self.lightLeaksEnabled = parameters.lightLeaksEnabled
        self.lightLeaksIntensity = parameters.lightLeaksIntensity
        self.lightLeaksEdge = parameters.lightLeaksEdge
        self.lightLeaksColor = parameters.lightLeaksColor
        self.lightLeaksFalloff = parameters.lightLeaksFalloff
        self.lightLeaksNoiseScale = parameters.lightLeaksNoiseScale
        self.lightLeaksSeed = parameters.lightLeaksSeed
        self.petzvalSwirlEnabled = parameters.petzvalSwirlEnabled
        self.petzvalSwirl = parameters.petzvalSwirl
        self.petzvalSwirlStrength = parameters.petzvalSwirlStrength
        self.petzvalFocusRadius = parameters.petzvalFocusRadius
        self.petzvalBokehSize = parameters.petzvalBokehSize
        self.dustHairScratchesEnabled = parameters.dustHairScratchesEnabled
        self.dustHairScratches = parameters.dustHairScratches
        self.dustDensity = parameters.dustDensity
        self.hairCount = parameters.hairCount
        self.scratchCount = parameters.scratchCount
        self.artifactPolarity = parameters.artifactPolarity
        self.dustHairScratchesSeed = parameters.dustHairScratchesSeed
        self.crossProcessEnabled = parameters.crossProcessEnabled
        self.crossProcess = parameters.crossProcess
        self.crossProcessShadowBias = parameters.crossProcessShadowBias
        self.crossProcessHighlightBias = parameters.crossProcessHighlightBias
        self.crossProcessSaturationBoost = parameters.crossProcessSaturationBoost
        self.crossProcessContrastBoost = parameters.crossProcessContrastBoost
        self.shoulderRolloffEnabled = parameters.shoulderRolloffEnabled
        self.shoulderRolloff = parameters.shoulderRolloff
        self.shoulderKneePoint = parameters.shoulderKneePoint
        self.shoulderStrength = parameters.shoulderStrength
        self.shoulderWarmth = parameters.shoulderWarmth
        self.veilingGlareEnabled = parameters.veilingGlareEnabled
        self.veilingGlare = parameters.veilingGlare
        self.veilingGlareBlurRatio = parameters.veilingGlareBlurRatio
        self.veilingGlareTint = parameters.veilingGlareTint
        self.veilingGlareContrastReduction = parameters.veilingGlareContrastReduction
        self.quickBokehEnabled = parameters.quickBokehEnabled
        self.quickBokeh = parameters.quickBokeh
        self.quickBokehAperture = parameters.quickBokehAperture
        self.quickBokehFocusPoint = parameters.quickBokehFocusPoint
        self.quickBokehUseDepth = parameters.quickBokehUseDepth
        self.apertureEnabled = parameters.apertureEnabled
        self.aperture = parameters.aperture
        self.apertureValue = parameters.apertureValue
        self.apertureFocusDisparity = parameters.apertureFocusDisparity
        self.apertureTransitionRange = parameters.apertureTransitionRange
        self.apertureShape = parameters.apertureShape
        self.apertureHighlightBoost = parameters.apertureHighlightBoost
        self.apertureSwirlAmount = parameters.apertureSwirlAmount
        self.apertureUseDepth = parameters.apertureUseDepth
        self.subjectIsolationEnabled = parameters.subjectIsolationEnabled
        self.subjectIsolation = parameters.subjectIsolation
        self.subjectIsolationSubjectSat = parameters.subjectIsolationSubjectSat
        self.subjectIsolationBackgroundSat = parameters.subjectIsolationBackgroundSat
        self.subjectIsolationSubjectExp = parameters.subjectIsolationSubjectExp
        self.subjectIsolationBackgroundExp = parameters.subjectIsolationBackgroundExp
        self.subjectIsolationSubjectHue = parameters.subjectIsolationSubjectHue
        self.subjectIsolationBackgroundHue = parameters.subjectIsolationBackgroundHue
        self.subjectIsolationFeather = parameters.subjectIsolationFeather
        self.subjectIsolationInvert = parameters.subjectIsolationInvert
        self.subjectIsolationUseDepth = parameters.subjectIsolationUseDepth
        self.depthAtmosphereEnabled = parameters.depthAtmosphereEnabled
        self.depthAtmosphere = parameters.depthAtmosphere
        self.depthAtmosphereDensity = parameters.depthAtmosphereDensity
        self.depthAtmosphereHazeColor = parameters.depthAtmosphereHazeColor
        self.depthAtmosphereNearDisparity = parameters.depthAtmosphereNearDisparity
        self.depthAtmosphereFarDisparity = parameters.depthAtmosphereFarDisparity
        self.depthAtmosphereUseDepth = parameters.depthAtmosphereUseDepth
        self.tiltShiftEnabled = parameters.tiltShiftEnabled
        self.tiltShift = parameters.tiltShift
        self.tiltShiftFocusBandY = parameters.tiltShiftFocusBandY
        self.tiltShiftBandWidth = parameters.tiltShiftBandWidth
        self.tiltShiftTransitionWidth = parameters.tiltShiftTransitionWidth
        self.tiltShiftTiltAngle = parameters.tiltShiftTiltAngle
        self.tiltShiftMaxBlurRadius = parameters.tiltShiftMaxBlurRadius
        self.tiltShiftUseDepth = parameters.tiltShiftUseDepth
        self.tiltShiftDepthBlendStrength = parameters.tiltShiftDepthBlendStrength
        self.tiltShiftFocusDisparity = parameters.tiltShiftFocusDisparity
        self.tiltShiftDepthTransitionRange = parameters.tiltShiftDepthTransitionRange
        self.halationUseDepth = parameters.halationUseDepth
        self.halationDepthGateMin = parameters.halationDepthGateMin
        self.halationDepthGateMax = parameters.halationDepthGateMax
        self.halationDepthFeather = parameters.halationDepthFeather
        self.grainUseDepth = parameters.grainUseDepth
        self.grainFocusDisparity = parameters.grainFocusDisparity
        self.grainFocusGrainScale = parameters.grainFocusGrainScale
        self.grainDefocusGrainScale = parameters.grainDefocusGrainScale
        self.chromaticAberrationUseDepth = parameters.chromaticAberrationUseDepth
        self.chromaticAberrationFocusDisparity = parameters.chromaticAberrationFocusDisparity
        self.chromaticAberrationOutOfFocusBoost = parameters.chromaticAberrationOutOfFocusBoost
        self.sabattierEnabled = parameters.sabattierEnabled
        self.sabattier = parameters.sabattier
        self.sabattierReverseThreshold = parameters.sabattierReverseThreshold
        self.sabattierReverseStrength = parameters.sabattierReverseStrength
        self.sabattierEdgeThreshold = parameters.sabattierEdgeThreshold
        self.sabattierEdgeBoost = parameters.sabattierEdgeBoost
        self.reticulationEnabled = parameters.reticulationEnabled
        self.reticulation = parameters.reticulation
        self.reticulationCellSize = parameters.reticulationCellSize
        self.reticulationEdgeWidth = parameters.reticulationEdgeWidth
        self.reticulationBumpStrength = parameters.reticulationBumpStrength
        self.reticulationDarkAmount = parameters.reticulationDarkAmount
        self.reticulationSeed = parameters.reticulationSeed
        self.newtonRingsEnabled = parameters.newtonRingsEnabled
        self.newtonRings = parameters.newtonRings
        self.newtonRingsCenterX = parameters.newtonRingsCenterX
        self.newtonRingsCenterY = parameters.newtonRingsCenterY
        self.newtonRingsSpacing = parameters.newtonRingsSpacing
        self.newtonRingsStrength = parameters.newtonRingsStrength
        self.newtonRingsFlatRegionSensitivity = parameters.newtonRingsFlatRegionSensitivity
        self.irAerochromeEnabled = parameters.irAerochromeEnabled
        self.irAerochrome = parameters.irAerochrome
        self.irAerochromeFoliageStrength = parameters.irAerochromeFoliageStrength
        self.irAerochromeSkyStrength = parameters.irAerochromeSkyStrength
        self.irAerochromeSkinStrength = parameters.irAerochromeSkinStrength
        self.irAerochromeFoliageDetectThreshold = parameters.irAerochromeFoliageDetectThreshold
        self.polaroidBorderEnabled = parameters.polaroidBorderEnabled
        self.polaroidBorderAgedness = parameters.polaroidBorderAgedness
        self.sprocketHoleEnabled = parameters.sprocketHoleEnabled
        self.sprocketHoleIntensity = parameters.sprocketHoleIntensity
        self.toneCurve = parameters.toneCurve
        self.hslAdjustments = parameters.hslAdjustments
        // `hslImplementation` is an app-wide setting — `EditorSession`
        // overrides it when enqueuing. Default keeps the parameters-only
        // init usable from tests and forward-compat decode paths.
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
        anamorphicEnabled: Bool = false,
        anamorphic: Float = 0,
        anamorphicStreakRatio: Float = 0.05,
        anamorphicTint: SIMD3<Float> = SIMD3<Float>(0.4, 0.7, 1.0),
        lightLeaksEnabled: Bool = false,
        lightLeaksIntensity: Float = 0,
        lightLeaksEdge: LightLeakEdge = .topLeftCorner,
        lightLeaksColor: SIMD3<Float> = SIMD3<Float>(1.0, 0.4, 0.3),
        lightLeaksFalloff: Float = 0.5,
        lightLeaksNoiseScale: Float = 1.5,
        lightLeaksSeed: UInt32 = 1234,
        petzvalSwirlEnabled: Bool = false,
        petzvalSwirl: Float = 0,
        petzvalSwirlStrength: Float = 0.6,
        petzvalFocusRadius: Float = 0.3,
        petzvalBokehSize: Float = 24,
        dustHairScratchesEnabled: Bool = false,
        dustHairScratches: Float = 0,
        dustDensity: Float = 0.3,
        hairCount: Float = 0.2,
        scratchCount: Float = 0.1,
        artifactPolarity: Float = -1.0,
        dustHairScratchesSeed: UInt32 = 5678,
        crossProcessEnabled: Bool = false,
        crossProcess: Float = 0,
        crossProcessShadowBias: SIMD3<Float> = SIMD3<Float>(-0.05, 0.03, 0.08),
        crossProcessHighlightBias: SIMD3<Float> = SIMD3<Float>(0.06, 0.02, -0.04),
        crossProcessSaturationBoost: Float = 1.4,
        crossProcessContrastBoost: Float = 1.2,
        shoulderRolloffEnabled: Bool = false,
        shoulderRolloff: Float = 0,
        shoulderKneePoint: Float = 0.6,
        shoulderStrength: Float = 0.5,
        shoulderWarmth: Float = 0.3,
        veilingGlareEnabled: Bool = false,
        veilingGlare: Float = 0,
        veilingGlareBlurRatio: Float = 0.03,
        veilingGlareTint: SIMD3<Float> = SIMD3<Float>(1.0, 0.95, 0.85),
        veilingGlareContrastReduction: Float = 0.5,
        quickBokehEnabled: Bool = false,
        quickBokeh: Float = 0,
        quickBokehAperture: Float = 0.5,
        quickBokehFocusPoint: SIMD2<Float> = SIMD2<Float>(0.5, 0.5),
        quickBokehUseDepth: Bool = true,
        apertureEnabled: Bool = false,
        aperture: Float = 0,
        apertureValue: Float = 0.5,
        apertureFocusDisparity: Float = 0.5,
        apertureTransitionRange: Float = 0.15,
        apertureShape: BokehShape = .circular,
        apertureHighlightBoost: Float = 1.5,
        apertureSwirlAmount: Float = 0.5,
        apertureUseDepth: Bool = true,
        subjectIsolationEnabled: Bool = false,
        subjectIsolation: Float = 0,
        subjectIsolationSubjectSat: Float = 0,
        subjectIsolationBackgroundSat: Float = -0.5,
        subjectIsolationSubjectExp: Float = 0,
        subjectIsolationBackgroundExp: Float = 0,
        subjectIsolationSubjectHue: Float = 0,
        subjectIsolationBackgroundHue: Float = 0,
        subjectIsolationFeather: Float = 0.1,
        subjectIsolationInvert: Float = 0,
        subjectIsolationUseDepth: Bool = true,
        depthAtmosphereEnabled: Bool = false,
        depthAtmosphere: Float = 0,
        depthAtmosphereDensity: Float = 2.0,
        depthAtmosphereHazeColor: SIMD3<Float> = SIMD3<Float>(0.85, 0.9, 1.0),
        depthAtmosphereNearDisparity: Float = 0.8,
        depthAtmosphereFarDisparity: Float = 0.1,
        depthAtmosphereUseDepth: Bool = true,
        tiltShiftEnabled: Bool = false,
        tiltShift: Float = 0,
        tiltShiftFocusBandY: Float = 0.5,
        tiltShiftBandWidth: Float = 0.15,
        tiltShiftTransitionWidth: Float = 0.1,
        tiltShiftTiltAngle: Float = 0,
        tiltShiftMaxBlurRadius: Float = 24,
        tiltShiftUseDepth: Bool = false,
        tiltShiftDepthBlendStrength: Float = 0.5,
        tiltShiftFocusDisparity: Float = 0.5,
        tiltShiftDepthTransitionRange: Float = 0.15,
        halationUseDepth: Bool = false,
        halationDepthGateMin: Float = 0.0,
        halationDepthGateMax: Float = 1.0,
        halationDepthFeather: Float = 0.1,
        grainUseDepth: Bool = false,
        grainFocusDisparity: Float = 0.5,
        grainFocusGrainScale: Float = 1.0,
        grainDefocusGrainScale: Float = 1.5,
        chromaticAberrationUseDepth: Bool = false,
        chromaticAberrationFocusDisparity: Float = 0.5,
        chromaticAberrationOutOfFocusBoost: Float = 1.5,
        sabattierEnabled: Bool = false,
        sabattier: Float = 0,
        sabattierReverseThreshold: Float = 0.6,
        sabattierReverseStrength: Float = 0.7,
        sabattierEdgeThreshold: Float = 0.05,
        sabattierEdgeBoost: Float = 0.5,
        reticulationEnabled: Bool = false,
        reticulation: Float = 0,
        reticulationCellSize: Float = 0.02,
        reticulationEdgeWidth: Float = 0.05,
        reticulationBumpStrength: Float = 0.01,
        reticulationDarkAmount: Float = 0.4,
        reticulationSeed: UInt32 = 9012,
        newtonRingsEnabled: Bool = false,
        newtonRings: Float = 0,
        newtonRingsCenterX: Float = 0.5,
        newtonRingsCenterY: Float = 0.5,
        newtonRingsSpacing: Float = 0.08,
        newtonRingsStrength: Float = 0.5,
        newtonRingsFlatRegionSensitivity: Float = 0.7,
        irAerochromeEnabled: Bool = false,
        irAerochrome: Float = 0,
        irAerochromeFoliageStrength: Float = 1.0,
        irAerochromeSkyStrength: Float = 0.7,
        irAerochromeSkinStrength: Float = 0.5,
        irAerochromeFoliageDetectThreshold: Float = 0.3,
        polaroidBorderEnabled: Bool = false,
        polaroidBorderAgedness: Float = 0.2,
        sprocketHoleEnabled: Bool = false,
        sprocketHoleIntensity: Float = 0.5,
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
        self.anamorphicEnabled = anamorphicEnabled
        self.anamorphic = anamorphic
        self.anamorphicStreakRatio = anamorphicStreakRatio
        self.anamorphicTint = anamorphicTint
        self.lightLeaksEnabled = lightLeaksEnabled
        self.lightLeaksIntensity = lightLeaksIntensity
        self.lightLeaksEdge = lightLeaksEdge
        self.lightLeaksColor = lightLeaksColor
        self.lightLeaksFalloff = lightLeaksFalloff
        self.lightLeaksNoiseScale = lightLeaksNoiseScale
        self.lightLeaksSeed = lightLeaksSeed
        self.petzvalSwirlEnabled = petzvalSwirlEnabled
        self.petzvalSwirl = petzvalSwirl
        self.petzvalSwirlStrength = petzvalSwirlStrength
        self.petzvalFocusRadius = petzvalFocusRadius
        self.petzvalBokehSize = petzvalBokehSize
        self.dustHairScratchesEnabled = dustHairScratchesEnabled
        self.dustHairScratches = dustHairScratches
        self.dustDensity = dustDensity
        self.hairCount = hairCount
        self.scratchCount = scratchCount
        self.artifactPolarity = artifactPolarity
        self.dustHairScratchesSeed = dustHairScratchesSeed
        self.crossProcessEnabled = crossProcessEnabled
        self.crossProcess = crossProcess
        self.crossProcessShadowBias = crossProcessShadowBias
        self.crossProcessHighlightBias = crossProcessHighlightBias
        self.crossProcessSaturationBoost = crossProcessSaturationBoost
        self.crossProcessContrastBoost = crossProcessContrastBoost
        self.shoulderRolloffEnabled = shoulderRolloffEnabled
        self.shoulderRolloff = shoulderRolloff
        self.shoulderKneePoint = shoulderKneePoint
        self.shoulderStrength = shoulderStrength
        self.shoulderWarmth = shoulderWarmth
        self.veilingGlareEnabled = veilingGlareEnabled
        self.veilingGlare = veilingGlare
        self.veilingGlareBlurRatio = veilingGlareBlurRatio
        self.veilingGlareTint = veilingGlareTint
        self.veilingGlareContrastReduction = veilingGlareContrastReduction
        self.quickBokehEnabled = quickBokehEnabled
        self.quickBokeh = quickBokeh
        self.quickBokehAperture = quickBokehAperture
        self.quickBokehFocusPoint = quickBokehFocusPoint
        self.quickBokehUseDepth = quickBokehUseDepth
        self.apertureEnabled = apertureEnabled
        self.aperture = aperture
        self.apertureValue = apertureValue
        self.apertureFocusDisparity = apertureFocusDisparity
        self.apertureTransitionRange = apertureTransitionRange
        self.apertureShape = apertureShape
        self.apertureHighlightBoost = apertureHighlightBoost
        self.apertureSwirlAmount = apertureSwirlAmount
        self.apertureUseDepth = apertureUseDepth
        self.subjectIsolationEnabled = subjectIsolationEnabled
        self.subjectIsolation = subjectIsolation
        self.subjectIsolationSubjectSat = subjectIsolationSubjectSat
        self.subjectIsolationBackgroundSat = subjectIsolationBackgroundSat
        self.subjectIsolationSubjectExp = subjectIsolationSubjectExp
        self.subjectIsolationBackgroundExp = subjectIsolationBackgroundExp
        self.subjectIsolationSubjectHue = subjectIsolationSubjectHue
        self.subjectIsolationBackgroundHue = subjectIsolationBackgroundHue
        self.subjectIsolationFeather = subjectIsolationFeather
        self.subjectIsolationInvert = subjectIsolationInvert
        self.subjectIsolationUseDepth = subjectIsolationUseDepth
        self.depthAtmosphereEnabled = depthAtmosphereEnabled
        self.depthAtmosphere = depthAtmosphere
        self.depthAtmosphereDensity = depthAtmosphereDensity
        self.depthAtmosphereHazeColor = depthAtmosphereHazeColor
        self.depthAtmosphereNearDisparity = depthAtmosphereNearDisparity
        self.depthAtmosphereFarDisparity = depthAtmosphereFarDisparity
        self.depthAtmosphereUseDepth = depthAtmosphereUseDepth
        self.tiltShiftEnabled = tiltShiftEnabled
        self.tiltShift = tiltShift
        self.tiltShiftFocusBandY = tiltShiftFocusBandY
        self.tiltShiftBandWidth = tiltShiftBandWidth
        self.tiltShiftTransitionWidth = tiltShiftTransitionWidth
        self.tiltShiftTiltAngle = tiltShiftTiltAngle
        self.tiltShiftMaxBlurRadius = tiltShiftMaxBlurRadius
        self.tiltShiftUseDepth = tiltShiftUseDepth
        self.tiltShiftDepthBlendStrength = tiltShiftDepthBlendStrength
        self.tiltShiftFocusDisparity = tiltShiftFocusDisparity
        self.tiltShiftDepthTransitionRange = tiltShiftDepthTransitionRange
        self.halationUseDepth = halationUseDepth
        self.halationDepthGateMin = halationDepthGateMin
        self.halationDepthGateMax = halationDepthGateMax
        self.halationDepthFeather = halationDepthFeather
        self.grainUseDepth = grainUseDepth
        self.grainFocusDisparity = grainFocusDisparity
        self.grainFocusGrainScale = grainFocusGrainScale
        self.grainDefocusGrainScale = grainDefocusGrainScale
        self.chromaticAberrationUseDepth = chromaticAberrationUseDepth
        self.chromaticAberrationFocusDisparity = chromaticAberrationFocusDisparity
        self.chromaticAberrationOutOfFocusBoost = chromaticAberrationOutOfFocusBoost
        self.sabattierEnabled = sabattierEnabled
        self.sabattier = sabattier
        self.sabattierReverseThreshold = sabattierReverseThreshold
        self.sabattierReverseStrength = sabattierReverseStrength
        self.sabattierEdgeThreshold = sabattierEdgeThreshold
        self.sabattierEdgeBoost = sabattierEdgeBoost
        self.reticulationEnabled = reticulationEnabled
        self.reticulation = reticulation
        self.reticulationCellSize = reticulationCellSize
        self.reticulationEdgeWidth = reticulationEdgeWidth
        self.reticulationBumpStrength = reticulationBumpStrength
        self.reticulationDarkAmount = reticulationDarkAmount
        self.reticulationSeed = reticulationSeed
        self.newtonRingsEnabled = newtonRingsEnabled
        self.newtonRings = newtonRings
        self.newtonRingsCenterX = newtonRingsCenterX
        self.newtonRingsCenterY = newtonRingsCenterY
        self.newtonRingsSpacing = newtonRingsSpacing
        self.newtonRingsStrength = newtonRingsStrength
        self.newtonRingsFlatRegionSensitivity = newtonRingsFlatRegionSensitivity
        self.irAerochromeEnabled = irAerochromeEnabled
        self.irAerochrome = irAerochrome
        self.irAerochromeFoliageStrength = irAerochromeFoliageStrength
        self.irAerochromeSkyStrength = irAerochromeSkyStrength
        self.irAerochromeSkinStrength = irAerochromeSkinStrength
        self.irAerochromeFoliageDetectThreshold = irAerochromeFoliageDetectThreshold
        self.polaroidBorderEnabled = polaroidBorderEnabled
        self.polaroidBorderAgedness = polaroidBorderAgedness
        self.sprocketHoleEnabled = sprocketHoleEnabled
        self.sprocketHoleIntensity = sprocketHoleIntensity
        self.toneCurve = toneCurve
        self.hslAdjustments = hslAdjustments
        self.hslImplementation = hslImplementation
        self.enabledMask = enabledMask
    }

    // MARK: - Enable-Mask Application

    /// Returns a snapshot where every parameter whose bit is clear in
    /// `enabledMask` has been replaced by its neutral value, then resets
    /// `enabledMask` to `.all`.
    ///
    /// Effects stay mask-agnostic: they consume the masked snapshot as if
    /// nothing were bypassed, and their `isActive` short-circuit falls
    /// out naturally (e.g. `vignetteIntensity == 0` deactivates
    /// `VignetteEffect`). Resetting `enabledMask` lets downstream dedup
    /// compare *effective* snapshots — toggling bypass on an already-
    /// neutral slider produces no render churn.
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
            // Film/optics primitives: clearing the per-effect mask bit
            // collapses the master intensity to 0. `isActive` is
            // `(enabled && master > 0)`, so the dispatch short-circuits
            // without also gating the enable flag. Ancillaries pass
            // through unchanged — they're meaningless when the master is 0.
            anamorphicEnabled: anamorphicEnabled,
            anamorphic: keep(.anamorphic, anamorphic, neutral: 0),
            anamorphicStreakRatio: anamorphicStreakRatio,
            anamorphicTint: anamorphicTint,
            lightLeaksEnabled: lightLeaksEnabled,
            lightLeaksIntensity: keep(.lightLeaks, lightLeaksIntensity, neutral: 0),
            lightLeaksEdge: lightLeaksEdge,
            lightLeaksColor: lightLeaksColor,
            lightLeaksFalloff: lightLeaksFalloff,
            lightLeaksNoiseScale: lightLeaksNoiseScale,
            lightLeaksSeed: lightLeaksSeed,
            petzvalSwirlEnabled: petzvalSwirlEnabled,
            petzvalSwirl: keep(.petzvalSwirl, petzvalSwirl, neutral: 0),
            petzvalSwirlStrength: petzvalSwirlStrength,
            petzvalFocusRadius: petzvalFocusRadius,
            petzvalBokehSize: petzvalBokehSize,
            dustHairScratchesEnabled: dustHairScratchesEnabled,
            dustHairScratches: keep(.dustHairScratches, dustHairScratches, neutral: 0),
            dustDensity: dustDensity,
            hairCount: hairCount,
            scratchCount: scratchCount,
            artifactPolarity: artifactPolarity,
            dustHairScratchesSeed: dustHairScratchesSeed,
            crossProcessEnabled: crossProcessEnabled,
            crossProcess: keep(.crossProcess, crossProcess, neutral: 0),
            crossProcessShadowBias: crossProcessShadowBias,
            crossProcessHighlightBias: crossProcessHighlightBias,
            crossProcessSaturationBoost: crossProcessSaturationBoost,
            crossProcessContrastBoost: crossProcessContrastBoost,
            shoulderRolloffEnabled: shoulderRolloffEnabled,
            shoulderRolloff: keep(.shoulderRolloff, shoulderRolloff, neutral: 0),
            shoulderKneePoint: shoulderKneePoint,
            shoulderStrength: shoulderStrength,
            shoulderWarmth: shoulderWarmth,
            veilingGlareEnabled: veilingGlareEnabled,
            veilingGlare: keep(.veilingGlare, veilingGlare, neutral: 0),
            veilingGlareBlurRatio: veilingGlareBlurRatio,
            veilingGlareTint: veilingGlareTint,
            veilingGlareContrastReduction: veilingGlareContrastReduction,
            // Depth primitives use the same master-only collapse.
            // QuickBokeh and Aperture share `depthBokeh` (see mask decl).
            quickBokehEnabled: quickBokehEnabled,
            quickBokeh: keep(.depthBokeh, quickBokeh, neutral: 0),
            quickBokehAperture: quickBokehAperture,
            quickBokehFocusPoint: quickBokehFocusPoint,
            quickBokehUseDepth: quickBokehUseDepth,
            apertureEnabled: apertureEnabled,
            aperture: keep(.depthBokeh, aperture, neutral: 0),
            apertureValue: apertureValue,
            apertureFocusDisparity: apertureFocusDisparity,
            apertureTransitionRange: apertureTransitionRange,
            apertureShape: apertureShape,
            apertureHighlightBoost: apertureHighlightBoost,
            apertureSwirlAmount: apertureSwirlAmount,
            apertureUseDepth: apertureUseDepth,
            subjectIsolationEnabled: subjectIsolationEnabled,
            subjectIsolation: keep(.subjectIsolation, subjectIsolation, neutral: 0),
            subjectIsolationSubjectSat: subjectIsolationSubjectSat,
            subjectIsolationBackgroundSat: subjectIsolationBackgroundSat,
            subjectIsolationSubjectExp: subjectIsolationSubjectExp,
            subjectIsolationBackgroundExp: subjectIsolationBackgroundExp,
            subjectIsolationSubjectHue: subjectIsolationSubjectHue,
            subjectIsolationBackgroundHue: subjectIsolationBackgroundHue,
            subjectIsolationFeather: subjectIsolationFeather,
            subjectIsolationInvert: subjectIsolationInvert,
            subjectIsolationUseDepth: subjectIsolationUseDepth,
            depthAtmosphereEnabled: depthAtmosphereEnabled,
            depthAtmosphere: keep(.depthAtmosphere, depthAtmosphere, neutral: 0),
            depthAtmosphereDensity: depthAtmosphereDensity,
            depthAtmosphereHazeColor: depthAtmosphereHazeColor,
            depthAtmosphereNearDisparity: depthAtmosphereNearDisparity,
            depthAtmosphereFarDisparity: depthAtmosphereFarDisparity,
            depthAtmosphereUseDepth: depthAtmosphereUseDepth,
            tiltShiftEnabled: tiltShiftEnabled,
            tiltShift: keep(.tiltShift, tiltShift, neutral: 0),
            tiltShiftFocusBandY: tiltShiftFocusBandY,
            tiltShiftBandWidth: tiltShiftBandWidth,
            tiltShiftTransitionWidth: tiltShiftTransitionWidth,
            tiltShiftTiltAngle: tiltShiftTiltAngle,
            tiltShiftMaxBlurRadius: tiltShiftMaxBlurRadius,
            tiltShiftUseDepth: tiltShiftUseDepth,
            tiltShiftDepthBlendStrength: tiltShiftDepthBlendStrength,
            tiltShiftFocusDisparity: tiltShiftFocusDisparity,
            tiltShiftDepthTransitionRange: tiltShiftDepthTransitionRange,
            // Depth-gating overlays: clearing the bit collapses
            // `useDepth` to false so the kernel runs its non-gated path.
            // Ancillaries pass through — no-ops while `useDepth` is false.
            halationUseDepth: keep(.halationDepth, halationUseDepth, neutral: false),
            halationDepthGateMin: halationDepthGateMin,
            halationDepthGateMax: halationDepthGateMax,
            halationDepthFeather: halationDepthFeather,
            grainUseDepth: keep(.grainDepth, grainUseDepth, neutral: false),
            grainFocusDisparity: grainFocusDisparity,
            grainFocusGrainScale: grainFocusGrainScale,
            grainDefocusGrainScale: grainDefocusGrainScale,
            chromaticAberrationUseDepth: keep(
                .chromaticAberrationDepth, chromaticAberrationUseDepth, neutral: false),
            chromaticAberrationFocusDisparity: chromaticAberrationFocusDisparity,
            chromaticAberrationOutOfFocusBoost: chromaticAberrationOutOfFocusBoost,
            // Stylistic accents: clearing the bit collapses the master
            // intensity to 0. Ancillaries pass through unchanged.
            sabattierEnabled: sabattierEnabled,
            sabattier: keep(.sabattier, sabattier, neutral: 0),
            sabattierReverseThreshold: sabattierReverseThreshold,
            sabattierReverseStrength: sabattierReverseStrength,
            sabattierEdgeThreshold: sabattierEdgeThreshold,
            sabattierEdgeBoost: sabattierEdgeBoost,
            reticulationEnabled: reticulationEnabled,
            reticulation: keep(.reticulation, reticulation, neutral: 0),
            reticulationCellSize: reticulationCellSize,
            reticulationEdgeWidth: reticulationEdgeWidth,
            reticulationBumpStrength: reticulationBumpStrength,
            reticulationDarkAmount: reticulationDarkAmount,
            reticulationSeed: reticulationSeed,
            newtonRingsEnabled: newtonRingsEnabled,
            newtonRings: keep(.newtonRings, newtonRings, neutral: 0),
            newtonRingsCenterX: newtonRingsCenterX,
            newtonRingsCenterY: newtonRingsCenterY,
            newtonRingsSpacing: newtonRingsSpacing,
            newtonRingsStrength: newtonRingsStrength,
            newtonRingsFlatRegionSensitivity: newtonRingsFlatRegionSensitivity,
            irAerochromeEnabled: irAerochromeEnabled,
            irAerochrome: keep(.irAerochrome, irAerochrome, neutral: 0),
            irAerochromeFoliageStrength: irAerochromeFoliageStrength,
            irAerochromeSkyStrength: irAerochromeSkyStrength,
            irAerochromeSkinStrength: irAerochromeSkinStrength,
            irAerochromeFoliageDetectThreshold: irAerochromeFoliageDetectThreshold,
            // Frames have no master intensity — clearing the bit
            // collapses `enabled` to false so the pipeline skips the frame.
            polaroidBorderEnabled: keep(.polaroidBorder, polaroidBorderEnabled, neutral: false),
            polaroidBorderAgedness: polaroidBorderAgedness,
            sprocketHoleEnabled: keep(.sprocketHole, sprocketHoleEnabled, neutral: false),
            sprocketHoleIntensity: sprocketHoleIntensity,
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
        anamorphicEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .anamorphicEnabled) ?? d.anamorphicEnabled
        anamorphic = try c.decodeIfPresent(Float.self, forKey: .anamorphic) ?? d.anamorphic
        anamorphicStreakRatio =
            try c.decodeIfPresent(Float.self, forKey: .anamorphicStreakRatio)
            ?? d.anamorphicStreakRatio
        anamorphicTint =
            try c.decodeIfPresent(SIMD3<Float>.self, forKey: .anamorphicTint) ?? d.anamorphicTint
        lightLeaksEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .lightLeaksEnabled) ?? d.lightLeaksEnabled
        lightLeaksIntensity =
            try c.decodeIfPresent(Float.self, forKey: .lightLeaksIntensity)
            ?? d.lightLeaksIntensity
        lightLeaksEdge =
            try c.decodeIfPresent(LightLeakEdge.self, forKey: .lightLeaksEdge) ?? d.lightLeaksEdge
        lightLeaksColor =
            try c.decodeIfPresent(SIMD3<Float>.self, forKey: .lightLeaksColor) ?? d.lightLeaksColor
        lightLeaksFalloff =
            try c.decodeIfPresent(Float.self, forKey: .lightLeaksFalloff) ?? d.lightLeaksFalloff
        lightLeaksNoiseScale =
            try c.decodeIfPresent(Float.self, forKey: .lightLeaksNoiseScale)
            ?? d.lightLeaksNoiseScale
        lightLeaksSeed =
            try c.decodeIfPresent(UInt32.self, forKey: .lightLeaksSeed) ?? d.lightLeaksSeed
        petzvalSwirlEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .petzvalSwirlEnabled) ?? d.petzvalSwirlEnabled
        petzvalSwirl =
            try c.decodeIfPresent(Float.self, forKey: .petzvalSwirl) ?? d.petzvalSwirl
        petzvalSwirlStrength =
            try c.decodeIfPresent(Float.self, forKey: .petzvalSwirlStrength)
            ?? d.petzvalSwirlStrength
        petzvalFocusRadius =
            try c.decodeIfPresent(Float.self, forKey: .petzvalFocusRadius) ?? d.petzvalFocusRadius
        petzvalBokehSize =
            try c.decodeIfPresent(Float.self, forKey: .petzvalBokehSize) ?? d.petzvalBokehSize
        dustHairScratchesEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .dustHairScratchesEnabled)
            ?? d.dustHairScratchesEnabled
        dustHairScratches =
            try c.decodeIfPresent(Float.self, forKey: .dustHairScratches) ?? d.dustHairScratches
        dustDensity = try c.decodeIfPresent(Float.self, forKey: .dustDensity) ?? d.dustDensity
        hairCount = try c.decodeIfPresent(Float.self, forKey: .hairCount) ?? d.hairCount
        scratchCount = try c.decodeIfPresent(Float.self, forKey: .scratchCount) ?? d.scratchCount
        artifactPolarity =
            try c.decodeIfPresent(Float.self, forKey: .artifactPolarity) ?? d.artifactPolarity
        dustHairScratchesSeed =
            try c.decodeIfPresent(UInt32.self, forKey: .dustHairScratchesSeed)
            ?? d.dustHairScratchesSeed
        crossProcessEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .crossProcessEnabled) ?? d.crossProcessEnabled
        crossProcess = try c.decodeIfPresent(Float.self, forKey: .crossProcess) ?? d.crossProcess
        crossProcessShadowBias =
            try c.decodeIfPresent(SIMD3<Float>.self, forKey: .crossProcessShadowBias)
            ?? d.crossProcessShadowBias
        crossProcessHighlightBias =
            try c.decodeIfPresent(SIMD3<Float>.self, forKey: .crossProcessHighlightBias)
            ?? d.crossProcessHighlightBias
        crossProcessSaturationBoost =
            try c.decodeIfPresent(Float.self, forKey: .crossProcessSaturationBoost)
            ?? d.crossProcessSaturationBoost
        crossProcessContrastBoost =
            try c.decodeIfPresent(Float.self, forKey: .crossProcessContrastBoost)
            ?? d.crossProcessContrastBoost
        shoulderRolloffEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .shoulderRolloffEnabled)
            ?? d.shoulderRolloffEnabled
        shoulderRolloff =
            try c.decodeIfPresent(Float.self, forKey: .shoulderRolloff) ?? d.shoulderRolloff
        shoulderKneePoint =
            try c.decodeIfPresent(Float.self, forKey: .shoulderKneePoint) ?? d.shoulderKneePoint
        shoulderStrength =
            try c.decodeIfPresent(Float.self, forKey: .shoulderStrength) ?? d.shoulderStrength
        shoulderWarmth =
            try c.decodeIfPresent(Float.self, forKey: .shoulderWarmth) ?? d.shoulderWarmth
        veilingGlareEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .veilingGlareEnabled) ?? d.veilingGlareEnabled
        veilingGlare = try c.decodeIfPresent(Float.self, forKey: .veilingGlare) ?? d.veilingGlare
        veilingGlareBlurRatio =
            try c.decodeIfPresent(Float.self, forKey: .veilingGlareBlurRatio)
            ?? d.veilingGlareBlurRatio
        veilingGlareTint =
            try c.decodeIfPresent(SIMD3<Float>.self, forKey: .veilingGlareTint)
            ?? d.veilingGlareTint
        veilingGlareContrastReduction =
            try c.decodeIfPresent(Float.self, forKey: .veilingGlareContrastReduction)
            ?? d.veilingGlareContrastReduction
        quickBokehEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .quickBokehEnabled) ?? d.quickBokehEnabled
        quickBokeh = try c.decodeIfPresent(Float.self, forKey: .quickBokeh) ?? d.quickBokeh
        quickBokehAperture =
            try c.decodeIfPresent(Float.self, forKey: .quickBokehAperture) ?? d.quickBokehAperture
        quickBokehFocusPoint =
            try c.decodeIfPresent(SIMD2<Float>.self, forKey: .quickBokehFocusPoint)
            ?? d.quickBokehFocusPoint
        quickBokehUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .quickBokehUseDepth) ?? d.quickBokehUseDepth
        apertureEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .apertureEnabled) ?? d.apertureEnabled
        aperture = try c.decodeIfPresent(Float.self, forKey: .aperture) ?? d.aperture
        apertureValue =
            try c.decodeIfPresent(Float.self, forKey: .apertureValue) ?? d.apertureValue
        apertureFocusDisparity =
            try c.decodeIfPresent(Float.self, forKey: .apertureFocusDisparity)
            ?? d.apertureFocusDisparity
        apertureTransitionRange =
            try c.decodeIfPresent(Float.self, forKey: .apertureTransitionRange)
            ?? d.apertureTransitionRange
        apertureShape =
            try c.decodeIfPresent(BokehShape.self, forKey: .apertureShape) ?? d.apertureShape
        apertureHighlightBoost =
            try c.decodeIfPresent(Float.self, forKey: .apertureHighlightBoost)
            ?? d.apertureHighlightBoost
        apertureSwirlAmount =
            try c.decodeIfPresent(Float.self, forKey: .apertureSwirlAmount)
            ?? d.apertureSwirlAmount
        apertureUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .apertureUseDepth) ?? d.apertureUseDepth
        subjectIsolationEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .subjectIsolationEnabled)
            ?? d.subjectIsolationEnabled
        subjectIsolation =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolation) ?? d.subjectIsolation
        subjectIsolationSubjectSat =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationSubjectSat)
            ?? d.subjectIsolationSubjectSat
        subjectIsolationBackgroundSat =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationBackgroundSat)
            ?? d.subjectIsolationBackgroundSat
        subjectIsolationSubjectExp =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationSubjectExp)
            ?? d.subjectIsolationSubjectExp
        subjectIsolationBackgroundExp =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationBackgroundExp)
            ?? d.subjectIsolationBackgroundExp
        subjectIsolationSubjectHue =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationSubjectHue)
            ?? d.subjectIsolationSubjectHue
        subjectIsolationBackgroundHue =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationBackgroundHue)
            ?? d.subjectIsolationBackgroundHue
        subjectIsolationFeather =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationFeather)
            ?? d.subjectIsolationFeather
        subjectIsolationInvert =
            try c.decodeIfPresent(Float.self, forKey: .subjectIsolationInvert)
            ?? d.subjectIsolationInvert
        subjectIsolationUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .subjectIsolationUseDepth)
            ?? d.subjectIsolationUseDepth
        depthAtmosphereEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .depthAtmosphereEnabled)
            ?? d.depthAtmosphereEnabled
        depthAtmosphere =
            try c.decodeIfPresent(Float.self, forKey: .depthAtmosphere) ?? d.depthAtmosphere
        depthAtmosphereDensity =
            try c.decodeIfPresent(Float.self, forKey: .depthAtmosphereDensity)
            ?? d.depthAtmosphereDensity
        depthAtmosphereHazeColor =
            try c.decodeIfPresent(SIMD3<Float>.self, forKey: .depthAtmosphereHazeColor)
            ?? d.depthAtmosphereHazeColor
        depthAtmosphereNearDisparity =
            try c.decodeIfPresent(Float.self, forKey: .depthAtmosphereNearDisparity)
            ?? d.depthAtmosphereNearDisparity
        depthAtmosphereFarDisparity =
            try c.decodeIfPresent(Float.self, forKey: .depthAtmosphereFarDisparity)
            ?? d.depthAtmosphereFarDisparity
        depthAtmosphereUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .depthAtmosphereUseDepth)
            ?? d.depthAtmosphereUseDepth
        tiltShiftEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .tiltShiftEnabled) ?? d.tiltShiftEnabled
        tiltShift = try c.decodeIfPresent(Float.self, forKey: .tiltShift) ?? d.tiltShift
        tiltShiftFocusBandY =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftFocusBandY)
            ?? d.tiltShiftFocusBandY
        tiltShiftBandWidth =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftBandWidth) ?? d.tiltShiftBandWidth
        tiltShiftTransitionWidth =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftTransitionWidth)
            ?? d.tiltShiftTransitionWidth
        tiltShiftTiltAngle =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftTiltAngle) ?? d.tiltShiftTiltAngle
        tiltShiftMaxBlurRadius =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftMaxBlurRadius)
            ?? d.tiltShiftMaxBlurRadius
        tiltShiftUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .tiltShiftUseDepth) ?? d.tiltShiftUseDepth
        tiltShiftDepthBlendStrength =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftDepthBlendStrength)
            ?? d.tiltShiftDepthBlendStrength
        tiltShiftFocusDisparity =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftFocusDisparity)
            ?? d.tiltShiftFocusDisparity
        tiltShiftDepthTransitionRange =
            try c.decodeIfPresent(Float.self, forKey: .tiltShiftDepthTransitionRange)
            ?? d.tiltShiftDepthTransitionRange
        // `useDepth` defaults to false for forward-compatible decoding —
        // legacy JSON blobs render bit-for-bit identically.
        halationUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .halationUseDepth) ?? d.halationUseDepth
        halationDepthGateMin =
            try c.decodeIfPresent(Float.self, forKey: .halationDepthGateMin)
            ?? d.halationDepthGateMin
        halationDepthGateMax =
            try c.decodeIfPresent(Float.self, forKey: .halationDepthGateMax)
            ?? d.halationDepthGateMax
        halationDepthFeather =
            try c.decodeIfPresent(Float.self, forKey: .halationDepthFeather)
            ?? d.halationDepthFeather
        grainUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .grainUseDepth) ?? d.grainUseDepth
        grainFocusDisparity =
            try c.decodeIfPresent(Float.self, forKey: .grainFocusDisparity)
            ?? d.grainFocusDisparity
        grainFocusGrainScale =
            try c.decodeIfPresent(Float.self, forKey: .grainFocusGrainScale)
            ?? d.grainFocusGrainScale
        grainDefocusGrainScale =
            try c.decodeIfPresent(Float.self, forKey: .grainDefocusGrainScale)
            ?? d.grainDefocusGrainScale
        chromaticAberrationUseDepth =
            try c.decodeIfPresent(Bool.self, forKey: .chromaticAberrationUseDepth)
            ?? d.chromaticAberrationUseDepth
        chromaticAberrationFocusDisparity =
            try c.decodeIfPresent(Float.self, forKey: .chromaticAberrationFocusDisparity)
            ?? d.chromaticAberrationFocusDisparity
        chromaticAberrationOutOfFocusBoost =
            try c.decodeIfPresent(Float.self, forKey: .chromaticAberrationOutOfFocusBoost)
            ?? d.chromaticAberrationOutOfFocusBoost
        sabattierEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .sabattierEnabled) ?? d.sabattierEnabled
        sabattier = try c.decodeIfPresent(Float.self, forKey: .sabattier) ?? d.sabattier
        sabattierReverseThreshold =
            try c.decodeIfPresent(Float.self, forKey: .sabattierReverseThreshold)
            ?? d.sabattierReverseThreshold
        sabattierReverseStrength =
            try c.decodeIfPresent(Float.self, forKey: .sabattierReverseStrength)
            ?? d.sabattierReverseStrength
        sabattierEdgeThreshold =
            try c.decodeIfPresent(Float.self, forKey: .sabattierEdgeThreshold)
            ?? d.sabattierEdgeThreshold
        sabattierEdgeBoost =
            try c.decodeIfPresent(Float.self, forKey: .sabattierEdgeBoost) ?? d.sabattierEdgeBoost
        reticulationEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .reticulationEnabled) ?? d.reticulationEnabled
        reticulation =
            try c.decodeIfPresent(Float.self, forKey: .reticulation) ?? d.reticulation
        reticulationCellSize =
            try c.decodeIfPresent(Float.self, forKey: .reticulationCellSize)
            ?? d.reticulationCellSize
        reticulationEdgeWidth =
            try c.decodeIfPresent(Float.self, forKey: .reticulationEdgeWidth)
            ?? d.reticulationEdgeWidth
        reticulationBumpStrength =
            try c.decodeIfPresent(Float.self, forKey: .reticulationBumpStrength)
            ?? d.reticulationBumpStrength
        reticulationDarkAmount =
            try c.decodeIfPresent(Float.self, forKey: .reticulationDarkAmount)
            ?? d.reticulationDarkAmount
        reticulationSeed =
            try c.decodeIfPresent(UInt32.self, forKey: .reticulationSeed) ?? d.reticulationSeed
        newtonRingsEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .newtonRingsEnabled) ?? d.newtonRingsEnabled
        newtonRings = try c.decodeIfPresent(Float.self, forKey: .newtonRings) ?? d.newtonRings
        newtonRingsCenterX =
            try c.decodeIfPresent(Float.self, forKey: .newtonRingsCenterX) ?? d.newtonRingsCenterX
        newtonRingsCenterY =
            try c.decodeIfPresent(Float.self, forKey: .newtonRingsCenterY) ?? d.newtonRingsCenterY
        newtonRingsSpacing =
            try c.decodeIfPresent(Float.self, forKey: .newtonRingsSpacing) ?? d.newtonRingsSpacing
        newtonRingsStrength =
            try c.decodeIfPresent(Float.self, forKey: .newtonRingsStrength)
            ?? d.newtonRingsStrength
        newtonRingsFlatRegionSensitivity =
            try c.decodeIfPresent(Float.self, forKey: .newtonRingsFlatRegionSensitivity)
            ?? d.newtonRingsFlatRegionSensitivity
        irAerochromeEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .irAerochromeEnabled) ?? d.irAerochromeEnabled
        irAerochrome =
            try c.decodeIfPresent(Float.self, forKey: .irAerochrome) ?? d.irAerochrome
        irAerochromeFoliageStrength =
            try c.decodeIfPresent(Float.self, forKey: .irAerochromeFoliageStrength)
            ?? d.irAerochromeFoliageStrength
        irAerochromeSkyStrength =
            try c.decodeIfPresent(Float.self, forKey: .irAerochromeSkyStrength)
            ?? d.irAerochromeSkyStrength
        irAerochromeSkinStrength =
            try c.decodeIfPresent(Float.self, forKey: .irAerochromeSkinStrength)
            ?? d.irAerochromeSkinStrength
        irAerochromeFoliageDetectThreshold =
            try c.decodeIfPresent(Float.self, forKey: .irAerochromeFoliageDetectThreshold)
            ?? d.irAerochromeFoliageDetectThreshold
        polaroidBorderEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .polaroidBorderEnabled)
            ?? d.polaroidBorderEnabled
        polaroidBorderAgedness =
            try c.decodeIfPresent(Float.self, forKey: .polaroidBorderAgedness)
            ?? d.polaroidBorderAgedness
        sprocketHoleEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .sprocketHoleEnabled) ?? d.sprocketHoleEnabled
        sprocketHoleIntensity =
            try c.decodeIfPresent(Float.self, forKey: .sprocketHoleIntensity)
            ?? d.sprocketHoleIntensity
        toneCurve =
            try c.decodeIfPresent(ToneCurveData.self, forKey: .toneCurve) ?? d.toneCurve
        hslAdjustments =
            try c.decodeIfPresent(HSLAdjustments.self, forKey: .hslAdjustments) ?? d.hslAdjustments
        // Persisted `hslImplementation` is ignored at apply time —
        // `EditorSession` overrides with the current app-wide setting
        // before enqueue.
        hslImplementation =
            try c.decodeIfPresent(HSLImplementation.self, forKey: .hslImplementation)
            ?? d.hslImplementation
        enabledMask =
            try c.decodeIfPresent(ParameterMask.self, forKey: .enabledMask) ?? d.enabledMask
    }
}
