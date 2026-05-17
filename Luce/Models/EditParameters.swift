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

    // MARK: - Tone curve & Color Mix

    /// Composite + per-channel tone curve.
    ///
    /// Identity = linear 0→1 per
    /// channel; the future Tone Curve section binds to this directly.
    /// The pipeline gate (`ToneCurveEffect.isActive`) short-circuits on
    /// identity, so leaving this at the default costs nothing.
    var toneCurve: ToneCurveData = .identity

    /// Per-band HSL adjustments.
    ///
    /// Identity = every band at zero; the
    /// future Color Mix section binds to this.
    var hslAdjustments: HSLAdjustments = .identity

    // MARK: - Enable Mask (F4 — per-slider bypass)

    /// Which slider parameters are currently active.
    ///
    /// Bits not in this
    /// mask are bypassed at effect time (the effect substitutes the
    /// neutral value) while the stored slider value is preserved.
    /// Default: all bits set — behaves exactly as before this was added.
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
