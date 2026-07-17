import Foundation
import Observation

/// Noise generation algorithm for film grain simulation.
enum GrainNoiseMode: Int, CaseIterable, Identifiable, Sendable, Codable {
    /// Perlin-style gradient noise with domain rotation. Isotropic, no grid artifacts.
    case organic = 0
    /// Grid-based value noise with Hermite interpolation. Digital / lo-fi character.
    case classic = 1
    /// Per-pixel Gaussian white noise. No spatial correlation, true random.
    case gaussian = 2

    var id: Int { rawValue }

    var displayName: String {
        switch self {
            case .organic: "Organic"
            case .classic: "Classic"
            case .gaussian: "Gaussian"
        }
    }
}

@MainActor
@Observable
final class EditParameters {
    // MARK: - ProRAW

    private(set) var isProRAW: Bool = false

    var proRAWEnabled: Bool = true

    // MARK: - Source Metadata (set at load time, not user-adjustable)

    private(set) var sourceTemperature: Float = 6500
    private(set) var sourceHasHDRData: Bool = false

    // MARK: - RAW Development

    @ObservationIgnored private var _rawExposure: Float = 0
    var rawExposure: Float {
        get {
            access(keyPath: \.rawExposure)
            return _rawExposure
        }
        set { setIfChanged(\.rawExposure, &_rawExposure, newValue, range: Self.rawExposureRange) }
    }

    @ObservationIgnored private var _rawTemperature: Float = 6500
    var rawTemperature: Float {
        get {
            access(keyPath: \.rawTemperature)
            return _rawTemperature
        }
        set {
            setIfChanged(\.rawTemperature, &_rawTemperature, newValue, range: Self.temperatureRange)
        }
    }

    var rawTemperatureEnabled: Bool = false

    @ObservationIgnored private var _rawTint: Float = 0
    var rawTint: Float {
        get {
            access(keyPath: \.rawTint)
            return _rawTint
        }
        set { setIfChanged(\.rawTint, &_rawTint, newValue, range: Self.tintRange) }
    }

    @ObservationIgnored private var _rawNoiseReduction: Float = 0.5
    var rawNoiseReduction: Float {
        get {
            access(keyPath: \.rawNoiseReduction)
            return _rawNoiseReduction
        }
        set {
            setIfChanged(
                \.rawNoiseReduction, &_rawNoiseReduction, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _rawSharpness: Float = 0.5
    var rawSharpness: Float {
        get {
            access(keyPath: \.rawSharpness)
            return _rawSharpness
        }
        set {
            setIfChanged(\.rawSharpness, &_rawSharpness, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _rawLocalToneMap: Float = 0.5
    var rawLocalToneMap: Float {
        get {
            access(keyPath: \.rawLocalToneMap)
            return _rawLocalToneMap
        }
        set {
            setIfChanged(
                \.rawLocalToneMap, &_rawLocalToneMap, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _rawBoostAmount: Float = 1.0
    var rawBoostAmount: Float {
        get {
            access(keyPath: \.rawBoostAmount)
            return _rawBoostAmount
        }
        set {
            setIfChanged(
                \.rawBoostAmount, &_rawBoostAmount, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _rawBoostShadowAmount: Float = 1.0
    var rawBoostShadowAmount: Float {
        get {
            access(keyPath: \.rawBoostShadowAmount)
            return _rawBoostShadowAmount
        }
        set {
            setIfChanged(
                \.rawBoostShadowAmount, &_rawBoostShadowAmount, newValue,
                range: Self.boostShadowRange)
        }
    }

    @ObservationIgnored private var _rawShadowBias: Float = 0
    var rawShadowBias: Float {
        get {
            access(keyPath: \.rawShadowBias)
            return _rawShadowBias
        }
        set { setIfChanged(\.rawShadowBias, &_rawShadowBias, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _rawContrast: Float = 0.5
    var rawContrast: Float {
        get {
            access(keyPath: \.rawContrast)
            return _rawContrast
        }
        set { setIfChanged(\.rawContrast, &_rawContrast, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _rawDetail: Float = 0
    var rawDetail: Float {
        get {
            access(keyPath: \.rawDetail)
            return _rawDetail
        }
        set { setIfChanged(\.rawDetail, &_rawDetail, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _rawColorNoiseReduction: Float = 0.5
    var rawColorNoiseReduction: Float {
        get {
            access(keyPath: \.rawColorNoiseReduction)
            return _rawColorNoiseReduction
        }
        set {
            setIfChanged(
                \.rawColorNoiseReduction, &_rawColorNoiseReduction, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _rawEDRAmount: Float = 0
    var rawEDRAmount: Float {
        get {
            access(keyPath: \.rawEDRAmount)
            return _rawEDRAmount
        }
        set { setIfChanged(\.rawEDRAmount, &_rawEDRAmount, newValue, range: Self.edrRange) }
    }

    @ObservationIgnored private var _rawMoireReduction: Float = 0
    var rawMoireReduction: Float {
        get {
            access(keyPath: \.rawMoireReduction)
            return _rawMoireReduction
        }
        set {
            setIfChanged(
                \.rawMoireReduction, &_rawMoireReduction, newValue, range: Self.positiveUnitRange)
        }
    }

    var rawLensCorrectionEnabled: Bool = true
    var rawGamutMappingEnabled: Bool = true
    var rawHighlightRecoveryEnabled: Bool = false

    // MARK: - Post-Process Tone (Metal pipeline)

    @ObservationIgnored private var _exposure: Float = 0
    var exposure: Float {
        get {
            access(keyPath: \.exposure)
            return _exposure
        }
        set { setIfChanged(\.exposure, &_exposure, newValue, range: Self.exposureRange) }
    }

    @ObservationIgnored private var _brightness: Float = 0
    var brightness: Float {
        get {
            access(keyPath: \.brightness)
            return _brightness
        }
        set { setIfChanged(\.brightness, &_brightness, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _highlights: Float = 0
    var highlights: Float {
        get {
            access(keyPath: \.highlights)
            return _highlights
        }
        set { setIfChanged(\.highlights, &_highlights, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _shadows: Float = 0
    var shadows: Float {
        get {
            access(keyPath: \.shadows)
            return _shadows
        }
        set { setIfChanged(\.shadows, &_shadows, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _temperature: Float = 6500
    var temperature: Float {
        get {
            access(keyPath: \.temperature)
            return _temperature
        }
        set { setIfChanged(\.temperature, &_temperature, newValue, range: Self.temperatureRange) }
    }

    @ObservationIgnored private var _tint: Float = 0
    var tint: Float {
        get {
            access(keyPath: \.tint)
            return _tint
        }
        set { setIfChanged(\.tint, &_tint, newValue, range: Self.tintRange) }
    }

    @ObservationIgnored private var _whites: Float = 0
    var whites: Float {
        get {
            access(keyPath: \.whites)
            return _whites
        }
        set { setIfChanged(\.whites, &_whites, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _blacks: Float = 0
    var blacks: Float {
        get {
            access(keyPath: \.blacks)
            return _blacks
        }
        set { setIfChanged(\.blacks, &_blacks, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _contrast: Float = 0
    var contrast: Float {
        get {
            access(keyPath: \.contrast)
            return _contrast
        }
        set { setIfChanged(\.contrast, &_contrast, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _saturation: Float = 0
    var saturation: Float {
        get {
            access(keyPath: \.saturation)
            return _saturation
        }
        set { setIfChanged(\.saturation, &_saturation, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _vibrance: Float = 0
    var vibrance: Float {
        get {
            access(keyPath: \.vibrance)
            return _vibrance
        }
        set { setIfChanged(\.vibrance, &_vibrance, newValue, range: Self.unitRange) }
    }

    // MARK: - Effects

    var halationEnabled: Bool = false

    @ObservationIgnored private var _halation: Float = 0.3
    var halation: Float {
        get {
            access(keyPath: \.halation)
            return _halation
        }
        set { setIfChanged(\.halation, &_halation, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _clarity: Float = 0
    var clarity: Float {
        get {
            access(keyPath: \.clarity)
            return _clarity
        }
        set { setIfChanged(\.clarity, &_clarity, newValue, range: Self.unitRange) }
    }

    @ObservationIgnored private var _texture: Float = 0
    var texture: Float {
        get {
            access(keyPath: \.texture)
            return _texture
        }
        set { setIfChanged(\.texture, &_texture, newValue, range: Self.unitRange) }
    }

    var hdrEnabled: Bool = false

    @ObservationIgnored private var _hdrIntensity: Float = 0.5
    var hdrIntensity: Float {
        get {
            access(keyPath: \.hdrIntensity)
            return _hdrIntensity
        }
        set {
            setIfChanged(\.hdrIntensity, &_hdrIntensity, newValue, range: Self.positiveUnitRange)
        }
    }

    var blackAndWhiteEnabled: Bool = false

    // MARK: - Vignette

    @ObservationIgnored private var _vignetteIntensity: Float = 0
    var vignetteIntensity: Float {
        get {
            access(keyPath: \.vignetteIntensity)
            return _vignetteIntensity
        }
        set {
            setIfChanged(
                \.vignetteIntensity, &_vignetteIntensity, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _vignetteMidpoint: Float = 0.5
    var vignetteMidpoint: Float {
        get {
            access(keyPath: \.vignetteMidpoint)
            return _vignetteMidpoint
        }
        set {
            setIfChanged(
                \.vignetteMidpoint, &_vignetteMidpoint, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _vignetteRoundness: Float = 0
    var vignetteRoundness: Float {
        get {
            access(keyPath: \.vignetteRoundness)
            return _vignetteRoundness
        }
        set {
            setIfChanged(\.vignetteRoundness, &_vignetteRoundness, newValue, range: Self.unitRange)
        }
    }

    @ObservationIgnored private var _vignetteFeather: Float = 0.5
    var vignetteFeather: Float {
        get {
            access(keyPath: \.vignetteFeather)
            return _vignetteFeather
        }
        set {
            setIfChanged(
                \.vignetteFeather, &_vignetteFeather, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _vignetteHighlightPriority: Float = 0
    var vignetteHighlightPriority: Float {
        get {
            access(keyPath: \.vignetteHighlightPriority)
            return _vignetteHighlightPriority
        }
        set {
            setIfChanged(
                \.vignetteHighlightPriority, &_vignetteHighlightPriority, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - Grain

    var grainNoiseMode: GrainNoiseMode = .organic

    @ObservationIgnored private var _grainIntensity: Float = 0
    var grainIntensity: Float {
        get {
            access(keyPath: \.grainIntensity)
            return _grainIntensity
        }
        set {
            setIfChanged(
                \.grainIntensity, &_grainIntensity, newValue, range: Self.grainIntensityRange)
        }
    }

    @ObservationIgnored private var _grainSize: Float = 0.35
    var grainSize: Float {
        get {
            access(keyPath: \.grainSize)
            return _grainSize
        }
        set { setIfChanged(\.grainSize, &_grainSize, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _grainRoughness: Float = 0.3
    var grainRoughness: Float {
        get {
            access(keyPath: \.grainRoughness)
            return _grainRoughness
        }
        set {
            setIfChanged(
                \.grainRoughness, &_grainRoughness, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _grainColorAmount: Float = 0.2
    var grainColorAmount: Float {
        get {
            access(keyPath: \.grainColorAmount)
            return _grainColorAmount
        }
        set {
            setIfChanged(
                \.grainColorAmount, &_grainColorAmount, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _grainLuminanceBias: Float = 0.5
    var grainLuminanceBias: Float {
        get {
            access(keyPath: \.grainLuminanceBias)
            return _grainLuminanceBias
        }
        set {
            setIfChanged(
                \.grainLuminanceBias, &_grainLuminanceBias, newValue, range: Self.positiveUnitRange)
        }
    }

    // MARK: - Chromatic Aberration

    @ObservationIgnored private var _chromaticAberrationIntensity: Float = 0
    var chromaticAberrationIntensity: Float {
        get {
            access(keyPath: \.chromaticAberrationIntensity)
            return _chromaticAberrationIntensity
        }
        set {
            setIfChanged(
                \.chromaticAberrationIntensity, &_chromaticAberrationIntensity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _chromaticAberrationRedShift: Float = 0.5
    var chromaticAberrationRedShift: Float {
        get {
            access(keyPath: \.chromaticAberrationRedShift)
            return _chromaticAberrationRedShift
        }
        set {
            setIfChanged(
                \.chromaticAberrationRedShift, &_chromaticAberrationRedShift, newValue,
                range: Self.unitRange)
        }
    }

    @ObservationIgnored private var _chromaticAberrationBlueShift: Float = -0.5
    var chromaticAberrationBlueShift: Float {
        get {
            access(keyPath: \.chromaticAberrationBlueShift)
            return _chromaticAberrationBlueShift
        }
        set {
            setIfChanged(
                \.chromaticAberrationBlueShift, &_chromaticAberrationBlueShift, newValue,
                range: Self.unitRange)
        }
    }

    // MARK: - AnamorphicFlare

    var anamorphicEnabled: Bool = false

    @ObservationIgnored private var _anamorphic: Float = 0
    var anamorphic: Float {
        get {
            access(keyPath: \.anamorphic)
            return _anamorphic
        }
        set { setIfChanged(\.anamorphic, &_anamorphic, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _anamorphicStreakRatio: Float = 0.05
    var anamorphicStreakRatio: Float {
        get {
            access(keyPath: \.anamorphicStreakRatio)
            return _anamorphicStreakRatio
        }
        set {
            setIfChanged(
                \.anamorphicStreakRatio, &_anamorphicStreakRatio, newValue,
                range: Self.anamorphicStreakRatioRange)
        }
    }

    /// Cyan-leaning anamorphic streak tint. SIMD3 not range-clamped — UI
    /// surfaces a color picker in a future polish pass; for now the default
    /// matches the iconic blue-cyan cinema flare.
    var anamorphicTint: SIMD3<Float> = SIMD3<Float>(0.4, 0.7, 1.0)

    // MARK: - LightLeaks

    var lightLeaksEnabled: Bool = false

    @ObservationIgnored private var _lightLeaksIntensity: Float = 0
    var lightLeaksIntensity: Float {
        get {
            access(keyPath: \.lightLeaksIntensity)
            return _lightLeaksIntensity
        }
        set {
            setIfChanged(
                \.lightLeaksIntensity, &_lightLeaksIntensity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var lightLeaksEdge: LightLeakEdge = .topLeftCorner

    var lightLeaksColor: SIMD3<Float> = SIMD3<Float>(1.0, 0.4, 0.3)

    @ObservationIgnored private var _lightLeaksFalloff: Float = 0.5
    var lightLeaksFalloff: Float {
        get {
            access(keyPath: \.lightLeaksFalloff)
            return _lightLeaksFalloff
        }
        set {
            setIfChanged(
                \.lightLeaksFalloff, &_lightLeaksFalloff, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _lightLeaksNoiseScale: Float = 1.5
    var lightLeaksNoiseScale: Float {
        get {
            access(keyPath: \.lightLeaksNoiseScale)
            return _lightLeaksNoiseScale
        }
        set {
            setIfChanged(
                \.lightLeaksNoiseScale, &_lightLeaksNoiseScale, newValue,
                range: Self.lightLeaksNoiseScaleRange)
        }
    }

    /// Seed for the deterministic value-noise pattern. Re-rolled by the
    /// "Reseed" button in the UI (incremented to produce a different mask).
    var lightLeaksSeed: UInt32 = 1234

    // MARK: - PetzvalSwirl

    var petzvalSwirlEnabled: Bool = false

    @ObservationIgnored private var _petzvalSwirl: Float = 0
    var petzvalSwirl: Float {
        get {
            access(keyPath: \.petzvalSwirl)
            return _petzvalSwirl
        }
        set {
            setIfChanged(\.petzvalSwirl, &_petzvalSwirl, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _petzvalSwirlStrength: Float = 0.6
    var petzvalSwirlStrength: Float {
        get {
            access(keyPath: \.petzvalSwirlStrength)
            return _petzvalSwirlStrength
        }
        set {
            setIfChanged(
                \.petzvalSwirlStrength, &_petzvalSwirlStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _petzvalFocusRadius: Float = 0.3
    var petzvalFocusRadius: Float {
        get {
            access(keyPath: \.petzvalFocusRadius)
            return _petzvalFocusRadius
        }
        set {
            setIfChanged(
                \.petzvalFocusRadius, &_petzvalFocusRadius, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _petzvalBokehSize: Float = 24
    var petzvalBokehSize: Float {
        get {
            access(keyPath: \.petzvalBokehSize)
            return _petzvalBokehSize
        }
        set {
            setIfChanged(
                \.petzvalBokehSize, &_petzvalBokehSize, newValue,
                range: Self.petzvalBokehSizeRange)
        }
    }

    // MARK: - DustHairScratches

    var dustHairScratchesEnabled: Bool = false

    @ObservationIgnored private var _dustHairScratches: Float = 0
    var dustHairScratches: Float {
        get {
            access(keyPath: \.dustHairScratches)
            return _dustHairScratches
        }
        set {
            setIfChanged(
                \.dustHairScratches, &_dustHairScratches, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _dustDensity: Float = 0.3
    var dustDensity: Float {
        get {
            access(keyPath: \.dustDensity)
            return _dustDensity
        }
        set { setIfChanged(\.dustDensity, &_dustDensity, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _hairCount: Float = 0.2
    var hairCount: Float {
        get {
            access(keyPath: \.hairCount)
            return _hairCount
        }
        set { setIfChanged(\.hairCount, &_hairCount, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _scratchCount: Float = 0.1
    var scratchCount: Float {
        get {
            access(keyPath: \.scratchCount)
            return _scratchCount
        }
        set {
            setIfChanged(\.scratchCount, &_scratchCount, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _artifactPolarity: Float = -1.0
    var artifactPolarity: Float {
        get {
            access(keyPath: \.artifactPolarity)
            return _artifactPolarity
        }
        set {
            setIfChanged(
                \.artifactPolarity, &_artifactPolarity, newValue,
                range: Self.artifactPolarityRange)
        }
    }

    var dustHairScratchesSeed: UInt32 = 5678

    // MARK: - CrossProcess

    var crossProcessEnabled: Bool = false

    @ObservationIgnored private var _crossProcess: Float = 0
    var crossProcess: Float {
        get {
            access(keyPath: \.crossProcess)
            return _crossProcess
        }
        set {
            setIfChanged(\.crossProcess, &_crossProcess, newValue, range: Self.positiveUnitRange)
        }
    }

    /// Per-channel shadow bias (R, G, B). Defaults bias toward green-cyan
    /// shadows — the C-41-in-E-6 signature.
    var crossProcessShadowBias: SIMD3<Float> = SIMD3<Float>(-0.05, 0.03, 0.08)

    /// Per-channel highlight bias. Defaults push highlights warm-magenta.
    var crossProcessHighlightBias: SIMD3<Float> = SIMD3<Float>(0.06, 0.02, -0.04)

    @ObservationIgnored private var _crossProcessSaturationBoost: Float = 1.4
    var crossProcessSaturationBoost: Float {
        get {
            access(keyPath: \.crossProcessSaturationBoost)
            return _crossProcessSaturationBoost
        }
        set {
            setIfChanged(
                \.crossProcessSaturationBoost, &_crossProcessSaturationBoost, newValue,
                range: Self.crossProcessSaturationRange)
        }
    }

    @ObservationIgnored private var _crossProcessContrastBoost: Float = 1.2
    var crossProcessContrastBoost: Float {
        get {
            access(keyPath: \.crossProcessContrastBoost)
            return _crossProcessContrastBoost
        }
        set {
            setIfChanged(
                \.crossProcessContrastBoost, &_crossProcessContrastBoost, newValue,
                range: Self.crossProcessContrastRange)
        }
    }

    // MARK: - ShoulderRolloff

    var shoulderRolloffEnabled: Bool = false

    @ObservationIgnored private var _shoulderRolloff: Float = 0
    var shoulderRolloff: Float {
        get {
            access(keyPath: \.shoulderRolloff)
            return _shoulderRolloff
        }
        set {
            setIfChanged(
                \.shoulderRolloff, &_shoulderRolloff, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _shoulderKneePoint: Float = 0.6
    var shoulderKneePoint: Float {
        get {
            access(keyPath: \.shoulderKneePoint)
            return _shoulderKneePoint
        }
        set {
            setIfChanged(
                \.shoulderKneePoint, &_shoulderKneePoint, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _shoulderStrength: Float = 0.5
    var shoulderStrength: Float {
        get {
            access(keyPath: \.shoulderStrength)
            return _shoulderStrength
        }
        set {
            setIfChanged(
                \.shoulderStrength, &_shoulderStrength, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _shoulderWarmth: Float = 0.3
    var shoulderWarmth: Float {
        get {
            access(keyPath: \.shoulderWarmth)
            return _shoulderWarmth
        }
        set {
            setIfChanged(
                \.shoulderWarmth, &_shoulderWarmth, newValue, range: Self.positiveUnitRange)
        }
    }

    // MARK: - VeilingGlare

    var veilingGlareEnabled: Bool = false

    @ObservationIgnored private var _veilingGlare: Float = 0
    var veilingGlare: Float {
        get {
            access(keyPath: \.veilingGlare)
            return _veilingGlare
        }
        set {
            setIfChanged(\.veilingGlare, &_veilingGlare, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _veilingGlareBlurRatio: Float = 0.03
    var veilingGlareBlurRatio: Float {
        get {
            access(keyPath: \.veilingGlareBlurRatio)
            return _veilingGlareBlurRatio
        }
        set {
            setIfChanged(
                \.veilingGlareBlurRatio, &_veilingGlareBlurRatio, newValue,
                range: Self.veilingGlareBlurRange)
        }
    }

    var veilingGlareTint: SIMD3<Float> = SIMD3<Float>(1.0, 0.95, 0.85)

    @ObservationIgnored private var _veilingGlareContrastReduction: Float = 0.5
    var veilingGlareContrastReduction: Float {
        get {
            access(keyPath: \.veilingGlareContrastReduction)
            return _veilingGlareContrastReduction
        }
        set {
            setIfChanged(
                \.veilingGlareContrastReduction, &_veilingGlareContrastReduction, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - QuickBokeh

    var quickBokehEnabled: Bool = false

    @ObservationIgnored private var _quickBokeh: Float = 0
    var quickBokeh: Float {
        get {
            access(keyPath: \.quickBokeh)
            return _quickBokeh
        }
        set {
            setIfChanged(\.quickBokeh, &_quickBokeh, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _quickBokehAperture: Float = 0.5
    var quickBokehAperture: Float {
        get {
            access(keyPath: \.quickBokehAperture)
            return _quickBokehAperture
        }
        set {
            setIfChanged(
                \.quickBokehAperture, &_quickBokehAperture, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var quickBokehFocusPoint: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)

    var quickBokehUseDepth: Bool = true

    // MARK: - Aperture

    var apertureEnabled: Bool = false

    @ObservationIgnored private var _aperture: Float = 0
    var aperture: Float {
        get {
            access(keyPath: \.aperture)
            return _aperture
        }
        set { setIfChanged(\.aperture, &_aperture, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _apertureValue: Float = 0.5
    var apertureValue: Float {
        get {
            access(keyPath: \.apertureValue)
            return _apertureValue
        }
        set {
            setIfChanged(\.apertureValue, &_apertureValue, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _apertureFocusDisparity: Float = 0.5
    var apertureFocusDisparity: Float {
        get {
            access(keyPath: \.apertureFocusDisparity)
            return _apertureFocusDisparity
        }
        set {
            setIfChanged(
                \.apertureFocusDisparity, &_apertureFocusDisparity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _apertureTransitionRange: Float = 0.15
    var apertureTransitionRange: Float {
        get {
            access(keyPath: \.apertureTransitionRange)
            return _apertureTransitionRange
        }
        set {
            setIfChanged(
                \.apertureTransitionRange, &_apertureTransitionRange, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var apertureShape: BokehShape = .circular

    @ObservationIgnored private var _apertureHighlightBoost: Float = 1.5
    var apertureHighlightBoost: Float {
        get {
            access(keyPath: \.apertureHighlightBoost)
            return _apertureHighlightBoost
        }
        set {
            setIfChanged(
                \.apertureHighlightBoost, &_apertureHighlightBoost, newValue,
                range: Self.apertureHighlightBoostRange)
        }
    }

    @ObservationIgnored private var _apertureSwirlAmount: Float = 0.5
    var apertureSwirlAmount: Float {
        get {
            access(keyPath: \.apertureSwirlAmount)
            return _apertureSwirlAmount
        }
        set {
            setIfChanged(
                \.apertureSwirlAmount, &_apertureSwirlAmount, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var apertureUseDepth: Bool = true

    // MARK: - SubjectIsolation

    var subjectIsolationEnabled: Bool = false

    @ObservationIgnored private var _subjectIsolation: Float = 0
    var subjectIsolation: Float {
        get {
            access(keyPath: \.subjectIsolation)
            return _subjectIsolation
        }
        set {
            setIfChanged(
                \.subjectIsolation, &_subjectIsolation, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationSubjectSat: Float = 0
    var subjectIsolationSubjectSat: Float {
        get {
            access(keyPath: \.subjectIsolationSubjectSat)
            return _subjectIsolationSubjectSat
        }
        set {
            setIfChanged(
                \.subjectIsolationSubjectSat, &_subjectIsolationSubjectSat, newValue,
                range: Self.unitRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationBackgroundSat: Float = -0.5
    var subjectIsolationBackgroundSat: Float {
        get {
            access(keyPath: \.subjectIsolationBackgroundSat)
            return _subjectIsolationBackgroundSat
        }
        set {
            setIfChanged(
                \.subjectIsolationBackgroundSat, &_subjectIsolationBackgroundSat, newValue,
                range: Self.unitRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationSubjectExp: Float = 0
    var subjectIsolationSubjectExp: Float {
        get {
            access(keyPath: \.subjectIsolationSubjectExp)
            return _subjectIsolationSubjectExp
        }
        set {
            setIfChanged(
                \.subjectIsolationSubjectExp, &_subjectIsolationSubjectExp, newValue,
                range: Self.exposureRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationBackgroundExp: Float = 0
    var subjectIsolationBackgroundExp: Float {
        get {
            access(keyPath: \.subjectIsolationBackgroundExp)
            return _subjectIsolationBackgroundExp
        }
        set {
            setIfChanged(
                \.subjectIsolationBackgroundExp, &_subjectIsolationBackgroundExp, newValue,
                range: Self.exposureRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationSubjectHue: Float = 0
    var subjectIsolationSubjectHue: Float {
        get {
            access(keyPath: \.subjectIsolationSubjectHue)
            return _subjectIsolationSubjectHue
        }
        set {
            setIfChanged(
                \.subjectIsolationSubjectHue, &_subjectIsolationSubjectHue, newValue,
                range: Self.unitRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationBackgroundHue: Float = 0
    var subjectIsolationBackgroundHue: Float {
        get {
            access(keyPath: \.subjectIsolationBackgroundHue)
            return _subjectIsolationBackgroundHue
        }
        set {
            setIfChanged(
                \.subjectIsolationBackgroundHue, &_subjectIsolationBackgroundHue, newValue,
                range: Self.unitRange)
        }
    }

    @ObservationIgnored private var _subjectIsolationFeather: Float = 0.1
    var subjectIsolationFeather: Float {
        get {
            access(keyPath: \.subjectIsolationFeather)
            return _subjectIsolationFeather
        }
        set {
            setIfChanged(
                \.subjectIsolationFeather, &_subjectIsolationFeather, newValue,
                range: Self.positiveUnitRange)
        }
    }

    /// Stored as a `Float` 0/1 (matches snapshot field) — the UI surfaces a
    /// boolean toggle that writes 0/1 here.
    @ObservationIgnored private var _subjectIsolationInvert: Float = 0
    var subjectIsolationInvert: Float {
        get {
            access(keyPath: \.subjectIsolationInvert)
            return _subjectIsolationInvert
        }
        set {
            setIfChanged(
                \.subjectIsolationInvert, &_subjectIsolationInvert, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var subjectIsolationUseDepth: Bool = true

    // MARK: - DepthAtmosphere

    var depthAtmosphereEnabled: Bool = false

    @ObservationIgnored private var _depthAtmosphere: Float = 0
    var depthAtmosphere: Float {
        get {
            access(keyPath: \.depthAtmosphere)
            return _depthAtmosphere
        }
        set {
            setIfChanged(
                \.depthAtmosphere, &_depthAtmosphere, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _depthAtmosphereDensity: Float = 2.0
    var depthAtmosphereDensity: Float {
        get {
            access(keyPath: \.depthAtmosphereDensity)
            return _depthAtmosphereDensity
        }
        set {
            setIfChanged(
                \.depthAtmosphereDensity, &_depthAtmosphereDensity, newValue,
                range: Self.depthAtmosphereDensityRange)
        }
    }

    var depthAtmosphereHazeColor: SIMD3<Float> = SIMD3<Float>(0.85, 0.9, 1.0)

    @ObservationIgnored private var _depthAtmosphereNearDisparity: Float = 0.8
    var depthAtmosphereNearDisparity: Float {
        get {
            access(keyPath: \.depthAtmosphereNearDisparity)
            return _depthAtmosphereNearDisparity
        }
        set {
            setIfChanged(
                \.depthAtmosphereNearDisparity, &_depthAtmosphereNearDisparity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _depthAtmosphereFarDisparity: Float = 0.1
    var depthAtmosphereFarDisparity: Float {
        get {
            access(keyPath: \.depthAtmosphereFarDisparity)
            return _depthAtmosphereFarDisparity
        }
        set {
            setIfChanged(
                \.depthAtmosphereFarDisparity, &_depthAtmosphereFarDisparity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var depthAtmosphereUseDepth: Bool = true

    // MARK: - TiltShift

    var tiltShiftEnabled: Bool = false

    @ObservationIgnored private var _tiltShift: Float = 0
    var tiltShift: Float {
        get {
            access(keyPath: \.tiltShift)
            return _tiltShift
        }
        set { setIfChanged(\.tiltShift, &_tiltShift, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _tiltShiftFocusBandY: Float = 0.5
    var tiltShiftFocusBandY: Float {
        get {
            access(keyPath: \.tiltShiftFocusBandY)
            return _tiltShiftFocusBandY
        }
        set {
            setIfChanged(
                \.tiltShiftFocusBandY, &_tiltShiftFocusBandY, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _tiltShiftBandWidth: Float = 0.15
    var tiltShiftBandWidth: Float {
        get {
            access(keyPath: \.tiltShiftBandWidth)
            return _tiltShiftBandWidth
        }
        set {
            setIfChanged(
                \.tiltShiftBandWidth, &_tiltShiftBandWidth, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _tiltShiftTransitionWidth: Float = 0.1
    var tiltShiftTransitionWidth: Float {
        get {
            access(keyPath: \.tiltShiftTransitionWidth)
            return _tiltShiftTransitionWidth
        }
        set {
            setIfChanged(
                \.tiltShiftTransitionWidth, &_tiltShiftTransitionWidth, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _tiltShiftTiltAngle: Float = 0
    var tiltShiftTiltAngle: Float {
        get {
            access(keyPath: \.tiltShiftTiltAngle)
            return _tiltShiftTiltAngle
        }
        set {
            setIfChanged(
                \.tiltShiftTiltAngle, &_tiltShiftTiltAngle, newValue,
                range: Self.tiltShiftAngleRange)
        }
    }

    @ObservationIgnored private var _tiltShiftMaxBlurRadius: Float = 24
    var tiltShiftMaxBlurRadius: Float {
        get {
            access(keyPath: \.tiltShiftMaxBlurRadius)
            return _tiltShiftMaxBlurRadius
        }
        set {
            setIfChanged(
                \.tiltShiftMaxBlurRadius, &_tiltShiftMaxBlurRadius, newValue,
                range: Self.tiltShiftMaxBlurRange)
        }
    }

    var tiltShiftUseDepth: Bool = false

    @ObservationIgnored private var _tiltShiftDepthBlendStrength: Float = 0.5
    var tiltShiftDepthBlendStrength: Float {
        get {
            access(keyPath: \.tiltShiftDepthBlendStrength)
            return _tiltShiftDepthBlendStrength
        }
        set {
            setIfChanged(
                \.tiltShiftDepthBlendStrength, &_tiltShiftDepthBlendStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _tiltShiftFocusDisparity: Float = 0.5
    var tiltShiftFocusDisparity: Float {
        get {
            access(keyPath: \.tiltShiftFocusDisparity)
            return _tiltShiftFocusDisparity
        }
        set {
            setIfChanged(
                \.tiltShiftFocusDisparity, &_tiltShiftFocusDisparity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _tiltShiftDepthTransitionRange: Float = 0.15
    var tiltShiftDepthTransitionRange: Float {
        get {
            access(keyPath: \.tiltShiftDepthTransitionRange)
            return _tiltShiftDepthTransitionRange
        }
        set {
            setIfChanged(
                \.tiltShiftDepthTransitionRange, &_tiltShiftDepthTransitionRange, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - Halation depth gating

    var halationUseDepth: Bool = false

    @ObservationIgnored private var _halationDepthGateMin: Float = 0.0
    var halationDepthGateMin: Float {
        get {
            access(keyPath: \.halationDepthGateMin)
            return _halationDepthGateMin
        }
        set {
            setIfChanged(
                \.halationDepthGateMin, &_halationDepthGateMin, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _halationDepthGateMax: Float = 1.0
    var halationDepthGateMax: Float {
        get {
            access(keyPath: \.halationDepthGateMax)
            return _halationDepthGateMax
        }
        set {
            setIfChanged(
                \.halationDepthGateMax, &_halationDepthGateMax, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _halationDepthFeather: Float = 0.1
    var halationDepthFeather: Float {
        get {
            access(keyPath: \.halationDepthFeather)
            return _halationDepthFeather
        }
        set {
            setIfChanged(
                \.halationDepthFeather, &_halationDepthFeather, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - Grain depth gating

    var grainUseDepth: Bool = false

    @ObservationIgnored private var _grainFocusDisparity: Float = 0.5
    var grainFocusDisparity: Float {
        get {
            access(keyPath: \.grainFocusDisparity)
            return _grainFocusDisparity
        }
        set {
            setIfChanged(
                \.grainFocusDisparity, &_grainFocusDisparity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _grainFocusGrainScale: Float = 1.0
    var grainFocusGrainScale: Float {
        get {
            access(keyPath: \.grainFocusGrainScale)
            return _grainFocusGrainScale
        }
        set {
            setIfChanged(
                \.grainFocusGrainScale, &_grainFocusGrainScale, newValue,
                range: Self.grainScaleRange)
        }
    }

    @ObservationIgnored private var _grainDefocusGrainScale: Float = 1.5
    var grainDefocusGrainScale: Float {
        get {
            access(keyPath: \.grainDefocusGrainScale)
            return _grainDefocusGrainScale
        }
        set {
            setIfChanged(
                \.grainDefocusGrainScale, &_grainDefocusGrainScale, newValue,
                range: Self.grainScaleRange)
        }
    }

    // MARK: - ChromaticAberration depth gating

    var chromaticAberrationUseDepth: Bool = false

    @ObservationIgnored private var _chromaticAberrationFocusDisparity: Float = 0.5
    var chromaticAberrationFocusDisparity: Float {
        get {
            access(keyPath: \.chromaticAberrationFocusDisparity)
            return _chromaticAberrationFocusDisparity
        }
        set {
            setIfChanged(
                \.chromaticAberrationFocusDisparity, &_chromaticAberrationFocusDisparity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _chromaticAberrationOutOfFocusBoost: Float = 1.5
    var chromaticAberrationOutOfFocusBoost: Float {
        get {
            access(keyPath: \.chromaticAberrationOutOfFocusBoost)
            return _chromaticAberrationOutOfFocusBoost
        }
        set {
            setIfChanged(
                \.chromaticAberrationOutOfFocusBoost, &_chromaticAberrationOutOfFocusBoost,
                newValue, range: Self.caBoostRange)
        }
    }

    // MARK: - Sabattier

    var sabattierEnabled: Bool = false

    @ObservationIgnored private var _sabattier: Float = 0
    var sabattier: Float {
        get {
            access(keyPath: \.sabattier)
            return _sabattier
        }
        set { setIfChanged(\.sabattier, &_sabattier, newValue, range: Self.positiveUnitRange) }
    }

    @ObservationIgnored private var _sabattierReverseThreshold: Float = 0.6
    var sabattierReverseThreshold: Float {
        get {
            access(keyPath: \.sabattierReverseThreshold)
            return _sabattierReverseThreshold
        }
        set {
            setIfChanged(
                \.sabattierReverseThreshold, &_sabattierReverseThreshold, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _sabattierReverseStrength: Float = 0.7
    var sabattierReverseStrength: Float {
        get {
            access(keyPath: \.sabattierReverseStrength)
            return _sabattierReverseStrength
        }
        set {
            setIfChanged(
                \.sabattierReverseStrength, &_sabattierReverseStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _sabattierEdgeThreshold: Float = 0.05
    var sabattierEdgeThreshold: Float {
        get {
            access(keyPath: \.sabattierEdgeThreshold)
            return _sabattierEdgeThreshold
        }
        set {
            setIfChanged(
                \.sabattierEdgeThreshold, &_sabattierEdgeThreshold, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _sabattierEdgeBoost: Float = 0.5
    var sabattierEdgeBoost: Float {
        get {
            access(keyPath: \.sabattierEdgeBoost)
            return _sabattierEdgeBoost
        }
        set {
            setIfChanged(
                \.sabattierEdgeBoost, &_sabattierEdgeBoost, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - Reticulation

    var reticulationEnabled: Bool = false

    @ObservationIgnored private var _reticulation: Float = 0
    var reticulation: Float {
        get {
            access(keyPath: \.reticulation)
            return _reticulation
        }
        set {
            setIfChanged(\.reticulation, &_reticulation, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _reticulationCellSize: Float = 0.02
    var reticulationCellSize: Float {
        get {
            access(keyPath: \.reticulationCellSize)
            return _reticulationCellSize
        }
        set {
            setIfChanged(
                \.reticulationCellSize, &_reticulationCellSize, newValue,
                range: Self.reticulationCellRange)
        }
    }

    @ObservationIgnored private var _reticulationEdgeWidth: Float = 0.05
    var reticulationEdgeWidth: Float {
        get {
            access(keyPath: \.reticulationEdgeWidth)
            return _reticulationEdgeWidth
        }
        set {
            setIfChanged(
                \.reticulationEdgeWidth, &_reticulationEdgeWidth, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _reticulationBumpStrength: Float = 0.01
    var reticulationBumpStrength: Float {
        get {
            access(keyPath: \.reticulationBumpStrength)
            return _reticulationBumpStrength
        }
        set {
            setIfChanged(
                \.reticulationBumpStrength, &_reticulationBumpStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _reticulationDarkAmount: Float = 0.4
    var reticulationDarkAmount: Float {
        get {
            access(keyPath: \.reticulationDarkAmount)
            return _reticulationDarkAmount
        }
        set {
            setIfChanged(
                \.reticulationDarkAmount, &_reticulationDarkAmount, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var reticulationSeed: UInt32 = 9012

    // MARK: - NewtonRings

    var newtonRingsEnabled: Bool = false

    @ObservationIgnored private var _newtonRings: Float = 0
    var newtonRings: Float {
        get {
            access(keyPath: \.newtonRings)
            return _newtonRings
        }
        set {
            setIfChanged(\.newtonRings, &_newtonRings, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _newtonRingsCenterX: Float = 0.5
    var newtonRingsCenterX: Float {
        get {
            access(keyPath: \.newtonRingsCenterX)
            return _newtonRingsCenterX
        }
        set {
            setIfChanged(
                \.newtonRingsCenterX, &_newtonRingsCenterX, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _newtonRingsCenterY: Float = 0.5
    var newtonRingsCenterY: Float {
        get {
            access(keyPath: \.newtonRingsCenterY)
            return _newtonRingsCenterY
        }
        set {
            setIfChanged(
                \.newtonRingsCenterY, &_newtonRingsCenterY, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _newtonRingsSpacing: Float = 0.08
    var newtonRingsSpacing: Float {
        get {
            access(keyPath: \.newtonRingsSpacing)
            return _newtonRingsSpacing
        }
        set {
            setIfChanged(
                \.newtonRingsSpacing, &_newtonRingsSpacing, newValue,
                range: Self.newtonRingsSpacingRange)
        }
    }

    @ObservationIgnored private var _newtonRingsStrength: Float = 0.5
    var newtonRingsStrength: Float {
        get {
            access(keyPath: \.newtonRingsStrength)
            return _newtonRingsStrength
        }
        set {
            setIfChanged(
                \.newtonRingsStrength, &_newtonRingsStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _newtonRingsFlatRegionSensitivity: Float = 0.7
    var newtonRingsFlatRegionSensitivity: Float {
        get {
            access(keyPath: \.newtonRingsFlatRegionSensitivity)
            return _newtonRingsFlatRegionSensitivity
        }
        set {
            setIfChanged(
                \.newtonRingsFlatRegionSensitivity, &_newtonRingsFlatRegionSensitivity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - IRAerochrome

    var irAerochromeEnabled: Bool = false

    @ObservationIgnored private var _irAerochrome: Float = 0
    var irAerochrome: Float {
        get {
            access(keyPath: \.irAerochrome)
            return _irAerochrome
        }
        set {
            setIfChanged(\.irAerochrome, &_irAerochrome, newValue, range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _irAerochromeFoliageStrength: Float = 1.0
    var irAerochromeFoliageStrength: Float {
        get {
            access(keyPath: \.irAerochromeFoliageStrength)
            return _irAerochromeFoliageStrength
        }
        set {
            setIfChanged(
                \.irAerochromeFoliageStrength, &_irAerochromeFoliageStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _irAerochromeSkyStrength: Float = 0.7
    var irAerochromeSkyStrength: Float {
        get {
            access(keyPath: \.irAerochromeSkyStrength)
            return _irAerochromeSkyStrength
        }
        set {
            setIfChanged(
                \.irAerochromeSkyStrength, &_irAerochromeSkyStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _irAerochromeSkinStrength: Float = 0.5
    var irAerochromeSkinStrength: Float {
        get {
            access(keyPath: \.irAerochromeSkinStrength)
            return _irAerochromeSkinStrength
        }
        set {
            setIfChanged(
                \.irAerochromeSkinStrength, &_irAerochromeSkinStrength, newValue,
                range: Self.positiveUnitRange)
        }
    }

    @ObservationIgnored private var _irAerochromeFoliageDetectThreshold: Float = 0.3
    var irAerochromeFoliageDetectThreshold: Float {
        get {
            access(keyPath: \.irAerochromeFoliageDetectThreshold)
            return _irAerochromeFoliageDetectThreshold
        }
        set {
            setIfChanged(
                \.irAerochromeFoliageDetectThreshold, &_irAerochromeFoliageDetectThreshold,
                newValue, range: Self.positiveUnitRange)
        }
    }

    // MARK: - Frames

    var polaroidBorderEnabled: Bool = false

    @ObservationIgnored private var _polaroidBorderAgedness: Float = 0.2
    var polaroidBorderAgedness: Float {
        get {
            access(keyPath: \.polaroidBorderAgedness)
            return _polaroidBorderAgedness
        }
        set {
            setIfChanged(
                \.polaroidBorderAgedness, &_polaroidBorderAgedness, newValue,
                range: Self.positiveUnitRange)
        }
    }

    var sprocketHoleEnabled: Bool = false

    @ObservationIgnored private var _sprocketHoleIntensity: Float = 0.5
    var sprocketHoleIntensity: Float {
        get {
            access(keyPath: \.sprocketHoleIntensity)
            return _sprocketHoleIntensity
        }
        set {
            setIfChanged(
                \.sprocketHoleIntensity, &_sprocketHoleIntensity, newValue,
                range: Self.positiveUnitRange)
        }
    }

    // MARK: - Tone curve & Color Mix

    /// Composite + per-channel tone curve. Identity = linear 0→1 ramps;
    /// `ToneCurveEffect.isActive` short-circuits on identity so leaving
    /// the default costs nothing.
    var toneCurve: ToneCurveData = .identity

    /// Per-band HSL adjustments. Identity = every band at zero;
    /// `HSLEffect.isActive` short-circuits on identity.
    var hslAdjustments: HSLAdjustments = .identity

    // MARK: - Enable Mask

    /// Bits clear in this mask cause the effect to substitute the
    /// neutral value at render time while preserving the stored slider
    /// value. Default `.all` = no bypass.
    var enabledMask: EditSnapshot.ParameterMask = .all

    // MARK: - Ranges

    static let exposureRange: ClosedRange<Float> = -5...5
    static let rawExposureRange: ClosedRange<Float> = -3...3
    static let unitRange: ClosedRange<Float> = -1...1
    static let positiveUnitRange: ClosedRange<Float> = 0...1
    static let boostShadowRange: ClosedRange<Float> = 0...2
    static let edrRange: ClosedRange<Float> = 0...2
    static let grainIntensityRange: ClosedRange<Float> = 0...3
    static let temperatureRange: ClosedRange<Float> = 2000...12000
    static let tintRange: ClosedRange<Float> = -150...150
    /// 0…1 streak ratio for `AnamorphicFlare` — fraction of `imageDiagonal`
    /// the horizontal blur covers. Defaults to ~0.05 (5% of diagonal).
    static let anamorphicStreakRatioRange: ClosedRange<Float> = 0...1
    /// 0…3 noise scale for `LightLeaks`. 1 ≈ source-image-sized cells.
    static let lightLeaksNoiseScaleRange: ClosedRange<Float> = 0...3
    /// 4…64 px bokeh radius for `PetzvalSwirl`. Resolution-agnostic;
    /// scaled to `imageDiagonal` inside the kernel.
    static let petzvalBokehSizeRange: ClosedRange<Float> = 4...64
    /// -1…1 polarity for `DustHairScratches`. -1 = pure dark artifacts,
    /// +1 = pure light, 0 = mixed.
    static let artifactPolarityRange: ClosedRange<Float> = -1...1
    /// 0…3 saturation multiplier for `CrossProcess` (1 = neutral).
    static let crossProcessSaturationRange: ClosedRange<Float> = 0...3
    /// 0…3 contrast multiplier for `CrossProcess` (1 = neutral).
    static let crossProcessContrastRange: ClosedRange<Float> = 0...3
    /// 0…0.2 low-pass blur radius (fraction of diagonal) for `VeilingGlare`.
    static let veilingGlareBlurRange: ClosedRange<Float> = 0...0.2
    /// 1…8 EV bokeh highlight boost for `Aperture`.
    static let apertureHighlightBoostRange: ClosedRange<Float> = 1...8
    /// 24…64 px tilt-shift maximum blur radius.
    static let tiltShiftMaxBlurRange: ClosedRange<Float> = 8...64
    /// -180…180 degrees tilt-shift band rotation.
    static let tiltShiftAngleRange: ClosedRange<Float> = -180...180
    /// 0…8 Beer-Lambert extinction density for `DepthAtmosphere`.
    static let depthAtmosphereDensityRange: ClosedRange<Float> = 0...8
    /// 0…3 grain-scale multiplier (focus / defocus) for grain depth gating.
    static let grainScaleRange: ClosedRange<Float> = 0...3
    /// 1…8 chromatic-aberration boost multiplier for the out-of-focus zone.
    static let caBoostRange: ClosedRange<Float> = 1...8
    /// 4…64 Newton-rings spacing in units of `imageDiagonal × 0.01`.
    static let newtonRingsSpacingRange: ClosedRange<Float> = 0.01...0.3
    /// 0.005…0.1 Reticulation cell size, in fraction of `imageDiagonal`.
    static let reticulationCellRange: ClosedRange<Float> = 0.005...0.1

    // MARK: - Defaults

    static let defaultRawExposure: Float = 0
    static let defaultRawTemperature: Float = 6500
    static let defaultRawTint: Float = 0
    static let defaultRawNoiseReduction: Float = 0.5
    static let defaultRawSharpness: Float = 0.5
    static let defaultRawLocalToneMap: Float = 0.5
    static let defaultRawBoostAmount: Float = 1.0
    static let defaultRawBoostShadowAmount: Float = 1.0
    static let defaultRawShadowBias: Float = 0
    static let defaultRawContrast: Float = 0.5
    static let defaultRawDetail: Float = 0
    static let defaultRawColorNoiseReduction: Float = 0.5
    static let defaultRawEDRAmount: Float = 0
    static let defaultRawMoireReduction: Float = 0
    static let defaultExposure: Float = 0
    static let defaultBrightness: Float = 0
    static let defaultHighlights: Float = 0
    static let defaultShadows: Float = 0
    static let defaultTemperature: Float = 6500
    static let defaultTint: Float = 0
    static let defaultWhites: Float = 0
    static let defaultBlacks: Float = 0
    static let defaultContrast: Float = 0
    static let defaultSaturation: Float = 0
    static let defaultVibrance: Float = 0
    static let defaultHalation: Float = 0.3
    static let defaultClarity: Float = 0
    static let defaultTexture: Float = 0
    static let defaultHDRIntensity: Float = 0.5
    static let defaultVignetteIntensity: Float = 0
    static let defaultVignetteMidpoint: Float = 0.5
    static let defaultVignetteRoundness: Float = 0
    static let defaultVignetteFeather: Float = 0.5
    static let defaultVignetteHighlightPriority: Float = 0
    static let defaultGrainIntensity: Float = 0
    static let defaultGrainSize: Float = 0.35
    static let defaultGrainRoughness: Float = 0.3
    static let defaultGrainColorAmount: Float = 0.2
    static let defaultGrainLuminanceBias: Float = 0.5
    static let defaultChromaticAberrationIntensity: Float = 0
    static let defaultChromaticAberrationRedShift: Float = 0.5
    static let defaultChromaticAberrationBlueShift: Float = -0.5

    // MARK: - Computed

    var hasChanges: Bool {
        rawExposure != Self.defaultRawExposure
            || rawTemperatureEnabled
            || rawTint != Self.defaultRawTint
            || rawNoiseReduction != Self.defaultRawNoiseReduction
            || rawSharpness != Self.defaultRawSharpness
            || rawLocalToneMap != Self.defaultRawLocalToneMap
            || rawBoostAmount != Self.defaultRawBoostAmount
            || rawBoostShadowAmount != Self.defaultRawBoostShadowAmount
            || rawShadowBias != Self.defaultRawShadowBias
            || rawContrast != Self.defaultRawContrast
            || rawDetail != Self.defaultRawDetail
            || rawColorNoiseReduction != Self.defaultRawColorNoiseReduction
            || rawEDRAmount != Self.defaultRawEDRAmount
            || rawMoireReduction != Self.defaultRawMoireReduction
            || !rawLensCorrectionEnabled
            || !rawGamutMappingEnabled
            || rawHighlightRecoveryEnabled
            || exposure != Self.defaultExposure
            || brightness != Self.defaultBrightness
            || highlights != Self.defaultHighlights
            || shadows != Self.defaultShadows
            || temperature != Self.defaultTemperature
            || tint != Self.defaultTint
            || whites != Self.defaultWhites
            || blacks != Self.defaultBlacks
            || contrast != Self.defaultContrast
            || saturation != Self.defaultSaturation
            || vibrance != Self.defaultVibrance
            || halationEnabled != false
            || halation != Self.defaultHalation
            || clarity != Self.defaultClarity
            || texture != Self.defaultTexture
            || hdrEnabled != false
            || hdrIntensity != Self.defaultHDRIntensity
            || blackAndWhiteEnabled
            || vignetteIntensity != Self.defaultVignetteIntensity
            || vignetteMidpoint != Self.defaultVignetteMidpoint
            || vignetteRoundness != Self.defaultVignetteRoundness
            || vignetteFeather != Self.defaultVignetteFeather
            || vignetteHighlightPriority != Self.defaultVignetteHighlightPriority
            || grainNoiseMode != .organic
            || grainIntensity != Self.defaultGrainIntensity
            || grainSize != Self.defaultGrainSize
            || grainRoughness != Self.defaultGrainRoughness
            || grainColorAmount != Self.defaultGrainColorAmount
            || grainLuminanceBias != Self.defaultGrainLuminanceBias
            || chromaticAberrationIntensity != Self.defaultChromaticAberrationIntensity
            || chromaticAberrationRedShift != Self.defaultChromaticAberrationRedShift
            || chromaticAberrationBlueShift != Self.defaultChromaticAberrationBlueShift
            || anamorphicEnabled
            || lightLeaksEnabled
            || petzvalSwirlEnabled
            || dustHairScratchesEnabled
            || crossProcessEnabled
            || shoulderRolloffEnabled
            || veilingGlareEnabled
            || quickBokehEnabled
            || apertureEnabled
            || subjectIsolationEnabled
            || depthAtmosphereEnabled
            || tiltShiftEnabled
            || halationUseDepth
            || grainUseDepth
            || chromaticAberrationUseDepth
            || sabattierEnabled
            || reticulationEnabled
            || newtonRingsEnabled
            || irAerochromeEnabled
            || polaroidBorderEnabled
            || sprocketHoleEnabled
            || !toneCurve.isIdentity
            || !hslAdjustments.isIdentity
            || proRAWEnabled != true
    }

    // MARK: - Methods

    func reset() {
        proRAWEnabled = true
        rawExposure = Self.defaultRawExposure
        rawTemperatureEnabled = false
        rawTemperature = Self.defaultRawTemperature
        rawTint = Self.defaultRawTint
        rawNoiseReduction = Self.defaultRawNoiseReduction
        rawSharpness = Self.defaultRawSharpness
        rawLocalToneMap = Self.defaultRawLocalToneMap
        rawBoostAmount = Self.defaultRawBoostAmount
        rawBoostShadowAmount = Self.defaultRawBoostShadowAmount
        rawShadowBias = Self.defaultRawShadowBias
        rawContrast = Self.defaultRawContrast
        rawDetail = Self.defaultRawDetail
        rawColorNoiseReduction = Self.defaultRawColorNoiseReduction
        rawEDRAmount = Self.defaultRawEDRAmount
        rawMoireReduction = Self.defaultRawMoireReduction
        rawLensCorrectionEnabled = true
        rawGamutMappingEnabled = true
        rawHighlightRecoveryEnabled = false
        exposure = Self.defaultExposure
        brightness = Self.defaultBrightness
        highlights = Self.defaultHighlights
        shadows = Self.defaultShadows
        temperature = Self.defaultTemperature
        tint = Self.defaultTint
        whites = Self.defaultWhites
        blacks = Self.defaultBlacks
        contrast = Self.defaultContrast
        saturation = Self.defaultSaturation
        vibrance = Self.defaultVibrance
        halationEnabled = false
        halation = Self.defaultHalation
        clarity = Self.defaultClarity
        texture = Self.defaultTexture
        hdrEnabled = false
        hdrIntensity = Self.defaultHDRIntensity
        blackAndWhiteEnabled = false
        vignetteIntensity = Self.defaultVignetteIntensity
        vignetteMidpoint = Self.defaultVignetteMidpoint
        vignetteRoundness = Self.defaultVignetteRoundness
        vignetteFeather = Self.defaultVignetteFeather
        vignetteHighlightPriority = Self.defaultVignetteHighlightPriority
        grainNoiseMode = .organic
        grainIntensity = Self.defaultGrainIntensity
        grainSize = Self.defaultGrainSize
        grainRoughness = Self.defaultGrainRoughness
        grainColorAmount = Self.defaultGrainColorAmount
        grainLuminanceBias = Self.defaultGrainLuminanceBias
        chromaticAberrationIntensity = Self.defaultChromaticAberrationIntensity
        chromaticAberrationRedShift = Self.defaultChromaticAberrationRedShift
        chromaticAberrationBlueShift = Self.defaultChromaticAberrationBlueShift
        // Mirrors `EditSnapshot.init(from:)` defaults bit-for-bit so that
        // reset → snapshot → init round-trips to an identity snapshot.
        anamorphicEnabled = false
        anamorphic = 0
        anamorphicStreakRatio = 0.05
        anamorphicTint = SIMD3<Float>(0.4, 0.7, 1.0)
        lightLeaksEnabled = false
        lightLeaksIntensity = 0
        lightLeaksEdge = .topLeftCorner
        lightLeaksColor = SIMD3<Float>(1.0, 0.4, 0.3)
        lightLeaksFalloff = 0.5
        lightLeaksNoiseScale = 1.5
        lightLeaksSeed = 1234
        petzvalSwirlEnabled = false
        petzvalSwirl = 0
        petzvalSwirlStrength = 0.6
        petzvalFocusRadius = 0.3
        petzvalBokehSize = 24
        dustHairScratchesEnabled = false
        dustHairScratches = 0
        dustDensity = 0.3
        hairCount = 0.2
        scratchCount = 0.1
        artifactPolarity = -1.0
        dustHairScratchesSeed = 5678
        crossProcessEnabled = false
        crossProcess = 0
        crossProcessShadowBias = SIMD3<Float>(-0.05, 0.03, 0.08)
        crossProcessHighlightBias = SIMD3<Float>(0.06, 0.02, -0.04)
        crossProcessSaturationBoost = 1.4
        crossProcessContrastBoost = 1.2
        shoulderRolloffEnabled = false
        shoulderRolloff = 0
        shoulderKneePoint = 0.6
        shoulderStrength = 0.5
        shoulderWarmth = 0.3
        veilingGlareEnabled = false
        veilingGlare = 0
        veilingGlareBlurRatio = 0.03
        veilingGlareTint = SIMD3<Float>(1.0, 0.95, 0.85)
        veilingGlareContrastReduction = 0.5
        quickBokehEnabled = false
        quickBokeh = 0
        quickBokehAperture = 0.5
        quickBokehFocusPoint = SIMD2<Float>(0.5, 0.5)
        quickBokehUseDepth = true
        apertureEnabled = false
        aperture = 0
        apertureValue = 0.5
        apertureFocusDisparity = 0.5
        apertureTransitionRange = 0.15
        apertureShape = .circular
        apertureHighlightBoost = 1.5
        apertureSwirlAmount = 0.5
        apertureUseDepth = true
        subjectIsolationEnabled = false
        subjectIsolation = 0
        subjectIsolationSubjectSat = 0
        subjectIsolationBackgroundSat = -0.5
        subjectIsolationSubjectExp = 0
        subjectIsolationBackgroundExp = 0
        subjectIsolationSubjectHue = 0
        subjectIsolationBackgroundHue = 0
        subjectIsolationFeather = 0.1
        subjectIsolationInvert = 0
        subjectIsolationUseDepth = true
        depthAtmosphereEnabled = false
        depthAtmosphere = 0
        depthAtmosphereDensity = 2.0
        depthAtmosphereHazeColor = SIMD3<Float>(0.85, 0.9, 1.0)
        depthAtmosphereNearDisparity = 0.8
        depthAtmosphereFarDisparity = 0.1
        depthAtmosphereUseDepth = true
        tiltShiftEnabled = false
        tiltShift = 0
        tiltShiftFocusBandY = 0.5
        tiltShiftBandWidth = 0.15
        tiltShiftTransitionWidth = 0.1
        tiltShiftTiltAngle = 0
        tiltShiftMaxBlurRadius = 24
        tiltShiftUseDepth = false
        tiltShiftDepthBlendStrength = 0.5
        tiltShiftFocusDisparity = 0.5
        tiltShiftDepthTransitionRange = 0.15
        halationUseDepth = false
        halationDepthGateMin = 0.0
        halationDepthGateMax = 1.0
        halationDepthFeather = 0.1
        grainUseDepth = false
        grainFocusDisparity = 0.5
        grainFocusGrainScale = 1.0
        grainDefocusGrainScale = 1.5
        chromaticAberrationUseDepth = false
        chromaticAberrationFocusDisparity = 0.5
        chromaticAberrationOutOfFocusBoost = 1.5
        sabattierEnabled = false
        sabattier = 0
        sabattierReverseThreshold = 0.6
        sabattierReverseStrength = 0.7
        sabattierEdgeThreshold = 0.05
        sabattierEdgeBoost = 0.5
        reticulationEnabled = false
        reticulation = 0
        reticulationCellSize = 0.02
        reticulationEdgeWidth = 0.05
        reticulationBumpStrength = 0.01
        reticulationDarkAmount = 0.4
        reticulationSeed = 9012
        newtonRingsEnabled = false
        newtonRings = 0
        newtonRingsCenterX = 0.5
        newtonRingsCenterY = 0.5
        newtonRingsSpacing = 0.08
        newtonRingsStrength = 0.5
        newtonRingsFlatRegionSensitivity = 0.7
        irAerochromeEnabled = false
        irAerochrome = 0
        irAerochromeFoliageStrength = 1.0
        irAerochromeSkyStrength = 0.7
        irAerochromeSkinStrength = 0.5
        irAerochromeFoliageDetectThreshold = 0.3
        polaroidBorderEnabled = false
        polaroidBorderAgedness = 0.2
        sprocketHoleEnabled = false
        sprocketHoleIntensity = 0.5
        toneCurve = .identity
        hslAdjustments = .identity
        enabledMask = .all
    }

    func configureProRAW(_ isProRAW: Bool) {
        self.isProRAW = isProRAW
    }

    func configureSourceTemperature(_ kelvin: Float) {
        sourceTemperature = kelvin.clamped(to: Self.temperatureRange)
    }

    func configureSourceHDR(_ hasHDRData: Bool) {
        sourceHasHDRData = hasHDRData
        if !hasHDRData {
            hdrEnabled = false
        }
    }

    // MARK: - Change-Guarded Setter

    /// Only fires a mutation notification if the clamped value differs from the current storage.
    ///
    /// This prevents redundant pipeline runs when the slider is at min/max bounds.
    private func setIfChanged(
        _ keyPath: KeyPath<EditParameters, Float>,
        _ storage: inout Float,
        _ newValue: Float,
        range: ClosedRange<Float>
    ) {
        let clamped = newValue.clamped(to: range)
        guard clamped != storage else { return }
        withMutation(keyPath: keyPath) {
            storage = clamped
        }
    }
}

// MARK: - Float Clamping

extension Float {
    fileprivate func clamped(to range: ClosedRange<Float>) -> Float {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
