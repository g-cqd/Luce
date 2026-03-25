import Foundation
import Observation

@Observable
final class EditParameters {

    // MARK: - ProRAW

    private(set) var isProRAW: Bool = false

    var proRAWEnabled: Bool = true

    // MARK: - Source Metadata (set at load time, not user-adjustable)

    /// Source illuminant color temperature in Kelvin, extracted from EXIF.
    /// Used as the Bradford adaptation source white point in TemperatureEffect.
    private(set) var sourceTemperature: Float = 6500

    // MARK: - RAW Development (CIRAWFilter-level, triggers re-decode)

    @ObservationIgnored private var _rawExposure: Float = 0
    var rawExposure: Float {
        get { access(keyPath: \.rawExposure); return _rawExposure }
        set { withMutation(keyPath: \.rawExposure) { _rawExposure = newValue.clamped(to: Self.exposureRange) } }
    }

    /// nil = use as-shot from EXIF. Setting a value overrides.
    @ObservationIgnored private var _rawTemperature: Float = 6500
    var rawTemperature: Float {
        get { access(keyPath: \.rawTemperature); return _rawTemperature }
        set { withMutation(keyPath: \.rawTemperature) { _rawTemperature = newValue.clamped(to: Self.temperatureRange) } }
    }

    var rawTemperatureEnabled: Bool = false

    @ObservationIgnored private var _rawTint: Float = 0
    var rawTint: Float {
        get { access(keyPath: \.rawTint); return _rawTint }
        set { withMutation(keyPath: \.rawTint) { _rawTint = newValue.clamped(to: Self.tintRange) } }
    }

    @ObservationIgnored private var _rawNoiseReduction: Float = 0.5
    var rawNoiseReduction: Float {
        get { access(keyPath: \.rawNoiseReduction); return _rawNoiseReduction }
        set { withMutation(keyPath: \.rawNoiseReduction) { _rawNoiseReduction = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _rawSharpness: Float = 0.5
    var rawSharpness: Float {
        get { access(keyPath: \.rawSharpness); return _rawSharpness }
        set { withMutation(keyPath: \.rawSharpness) { _rawSharpness = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _rawLocalToneMap: Float = 0.5
    var rawLocalToneMap: Float {
        get { access(keyPath: \.rawLocalToneMap); return _rawLocalToneMap }
        set { withMutation(keyPath: \.rawLocalToneMap) { _rawLocalToneMap = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    // MARK: - Basic Adjustments (backed by @ObservationIgnored storage to avoid didSet recursion)

    @ObservationIgnored private var _exposure: Float = 0
    var exposure: Float {
        get {
            access(keyPath: \.exposure)
            return _exposure
        }
        set {
            withMutation(keyPath: \.exposure) {
                _exposure = newValue.clamped(to: Self.exposureRange)
            }
        }
    }

    @ObservationIgnored private var _brightness: Float = 0
    var brightness: Float {
        get {
            access(keyPath: \.brightness)
            return _brightness
        }
        set {
            withMutation(keyPath: \.brightness) {
                _brightness = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    @ObservationIgnored private var _highlights: Float = 0
    var highlights: Float {
        get {
            access(keyPath: \.highlights)
            return _highlights
        }
        set {
            withMutation(keyPath: \.highlights) {
                _highlights = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    @ObservationIgnored private var _shadows: Float = 0
    var shadows: Float {
        get {
            access(keyPath: \.shadows)
            return _shadows
        }
        set {
            withMutation(keyPath: \.shadows) {
                _shadows = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    @ObservationIgnored private var _temperature: Float = 6500
    var temperature: Float {
        get {
            access(keyPath: \.temperature)
            return _temperature
        }
        set {
            withMutation(keyPath: \.temperature) {
                _temperature = newValue.clamped(to: Self.temperatureRange)
            }
        }
    }

    @ObservationIgnored private var _whites: Float = 0
    var whites: Float {
        get {
            access(keyPath: \.whites)
            return _whites
        }
        set {
            withMutation(keyPath: \.whites) {
                _whites = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    @ObservationIgnored private var _blacks: Float = 0
    var blacks: Float {
        get {
            access(keyPath: \.blacks)
            return _blacks
        }
        set {
            withMutation(keyPath: \.blacks) {
                _blacks = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    @ObservationIgnored private var _contrast: Float = 0
    var contrast: Float {
        get {
            access(keyPath: \.contrast)
            return _contrast
        }
        set {
            withMutation(keyPath: \.contrast) {
                _contrast = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    // MARK: - Effects

    var halationEnabled: Bool = false

    @ObservationIgnored private var _halation: Float = 0.3
    var halation: Float {
        get {
            access(keyPath: \.halation)
            return _halation
        }
        set {
            withMutation(keyPath: \.halation) {
                _halation = newValue.clamped(to: Self.positiveUnitRange)
            }
        }
    }

    @ObservationIgnored private var _clarity: Float = 0
    var clarity: Float {
        get {
            access(keyPath: \.clarity)
            return _clarity
        }
        set {
            withMutation(keyPath: \.clarity) {
                _clarity = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    @ObservationIgnored private var _texture: Float = 0
    var texture: Float {
        get {
            access(keyPath: \.texture)
            return _texture
        }
        set {
            withMutation(keyPath: \.texture) {
                _texture = newValue.clamped(to: Self.unitRange)
            }
        }
    }

    var hdrEnabled: Bool = false

    @ObservationIgnored private var _hdrIntensity: Float = 0.5
    var hdrIntensity: Float {
        get {
            access(keyPath: \.hdrIntensity)
            return _hdrIntensity
        }
        set {
            withMutation(keyPath: \.hdrIntensity) {
                _hdrIntensity = newValue.clamped(to: Self.positiveUnitRange)
            }
        }
    }

    // MARK: - Vignette

    @ObservationIgnored private var _vignetteIntensity: Float = 0
    var vignetteIntensity: Float {
        get { access(keyPath: \.vignetteIntensity); return _vignetteIntensity }
        set { withMutation(keyPath: \.vignetteIntensity) { _vignetteIntensity = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _vignetteMidpoint: Float = 0.5
    var vignetteMidpoint: Float {
        get { access(keyPath: \.vignetteMidpoint); return _vignetteMidpoint }
        set { withMutation(keyPath: \.vignetteMidpoint) { _vignetteMidpoint = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _vignetteRoundness: Float = 0
    var vignetteRoundness: Float {
        get { access(keyPath: \.vignetteRoundness); return _vignetteRoundness }
        set { withMutation(keyPath: \.vignetteRoundness) { _vignetteRoundness = newValue.clamped(to: Self.unitRange) } }
    }

    @ObservationIgnored private var _vignetteFeather: Float = 0.5
    var vignetteFeather: Float {
        get { access(keyPath: \.vignetteFeather); return _vignetteFeather }
        set { withMutation(keyPath: \.vignetteFeather) { _vignetteFeather = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _vignetteHighlightPriority: Float = 0
    var vignetteHighlightPriority: Float {
        get { access(keyPath: \.vignetteHighlightPriority); return _vignetteHighlightPriority }
        set { withMutation(keyPath: \.vignetteHighlightPriority) { _vignetteHighlightPriority = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    // MARK: - Grain

    @ObservationIgnored private var _grainIntensity: Float = 0
    var grainIntensity: Float {
        get { access(keyPath: \.grainIntensity); return _grainIntensity }
        set { withMutation(keyPath: \.grainIntensity) { _grainIntensity = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _grainSize: Float = 0.35
    var grainSize: Float {
        get { access(keyPath: \.grainSize); return _grainSize }
        set { withMutation(keyPath: \.grainSize) { _grainSize = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _grainRoughness: Float = 0.3
    var grainRoughness: Float {
        get { access(keyPath: \.grainRoughness); return _grainRoughness }
        set { withMutation(keyPath: \.grainRoughness) { _grainRoughness = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _grainColorAmount: Float = 0.2
    var grainColorAmount: Float {
        get { access(keyPath: \.grainColorAmount); return _grainColorAmount }
        set { withMutation(keyPath: \.grainColorAmount) { _grainColorAmount = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _grainLuminanceBias: Float = 0.5
    var grainLuminanceBias: Float {
        get { access(keyPath: \.grainLuminanceBias); return _grainLuminanceBias }
        set { withMutation(keyPath: \.grainLuminanceBias) { _grainLuminanceBias = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    // MARK: - Chromatic Aberration

    @ObservationIgnored private var _chromaticAberrationIntensity: Float = 0
    var chromaticAberrationIntensity: Float {
        get { access(keyPath: \.chromaticAberrationIntensity); return _chromaticAberrationIntensity }
        set { withMutation(keyPath: \.chromaticAberrationIntensity) { _chromaticAberrationIntensity = newValue.clamped(to: Self.positiveUnitRange) } }
    }

    @ObservationIgnored private var _chromaticAberrationRedShift: Float = 0.5
    var chromaticAberrationRedShift: Float {
        get { access(keyPath: \.chromaticAberrationRedShift); return _chromaticAberrationRedShift }
        set { withMutation(keyPath: \.chromaticAberrationRedShift) { _chromaticAberrationRedShift = newValue.clamped(to: Self.unitRange) } }
    }

    @ObservationIgnored private var _chromaticAberrationBlueShift: Float = -0.5
    var chromaticAberrationBlueShift: Float {
        get { access(keyPath: \.chromaticAberrationBlueShift); return _chromaticAberrationBlueShift }
        set { withMutation(keyPath: \.chromaticAberrationBlueShift) { _chromaticAberrationBlueShift = newValue.clamped(to: Self.unitRange) } }
    }

    // MARK: - Ranges

    static let exposureRange: ClosedRange<Float> = -5...5
    static let unitRange: ClosedRange<Float> = -1...1
    static let positiveUnitRange: ClosedRange<Float> = 0...1
    static let temperatureRange: ClosedRange<Float> = 2000...12000
    static let tintRange: ClosedRange<Float> = -150...150

    // MARK: - Defaults

    static let defaultRawExposure: Float = 0
    static let defaultRawTemperature: Float = 6500
    static let defaultRawTint: Float = 0
    static let defaultRawNoiseReduction: Float = 0.5
    static let defaultRawSharpness: Float = 0.5
    static let defaultRawLocalToneMap: Float = 0.5
    static let defaultExposure: Float = 0
    static let defaultBrightness: Float = 0
    static let defaultHighlights: Float = 0
    static let defaultShadows: Float = 0
    static let defaultTemperature: Float = 6500
    static let defaultWhites: Float = 0
    static let defaultBlacks: Float = 0
    static let defaultContrast: Float = 0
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
            || exposure != Self.defaultExposure
            || brightness != Self.defaultBrightness
            || highlights != Self.defaultHighlights
            || shadows != Self.defaultShadows
            || temperature != Self.defaultTemperature
            || whites != Self.defaultWhites
            || blacks != Self.defaultBlacks
            || contrast != Self.defaultContrast
            || halationEnabled != false
            || halation != Self.defaultHalation
            || clarity != Self.defaultClarity
            || texture != Self.defaultTexture
            || hdrEnabled != false
            || hdrIntensity != Self.defaultHDRIntensity
            || vignetteIntensity != Self.defaultVignetteIntensity
            || grainIntensity != Self.defaultGrainIntensity
            || chromaticAberrationIntensity != Self.defaultChromaticAberrationIntensity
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
        exposure = Self.defaultExposure
        brightness = Self.defaultBrightness
        highlights = Self.defaultHighlights
        shadows = Self.defaultShadows
        temperature = Self.defaultTemperature
        whites = Self.defaultWhites
        blacks = Self.defaultBlacks
        contrast = Self.defaultContrast
        halationEnabled = false
        halation = Self.defaultHalation
        clarity = Self.defaultClarity
        texture = Self.defaultTexture
        hdrEnabled = false
        hdrIntensity = Self.defaultHDRIntensity
        vignetteIntensity = Self.defaultVignetteIntensity
        vignetteMidpoint = Self.defaultVignetteMidpoint
        vignetteRoundness = Self.defaultVignetteRoundness
        vignetteFeather = Self.defaultVignetteFeather
        vignetteHighlightPriority = Self.defaultVignetteHighlightPriority
        grainIntensity = Self.defaultGrainIntensity
        grainSize = Self.defaultGrainSize
        grainRoughness = Self.defaultGrainRoughness
        grainColorAmount = Self.defaultGrainColorAmount
        grainLuminanceBias = Self.defaultGrainLuminanceBias
        chromaticAberrationIntensity = Self.defaultChromaticAberrationIntensity
        chromaticAberrationRedShift = Self.defaultChromaticAberrationRedShift
        chromaticAberrationBlueShift = Self.defaultChromaticAberrationBlueShift
    }

    func configureProRAW(_ isProRAW: Bool) {
        self.isProRAW = isProRAW
    }

    func configureSourceTemperature(_ kelvin: Float) {
        sourceTemperature = kelvin.clamped(to: Self.temperatureRange)
    }
}

// MARK: - Float Clamping

private extension Float {
    func clamped(to range: ClosedRange<Float>) -> Float {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
