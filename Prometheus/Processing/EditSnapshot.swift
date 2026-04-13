import Foundation
import Synchronization

/// A frozen, value-type snapshot of all editing parameters at a point in time.
///
/// `EditSnapshot` is the unit of work for the processing queue. When any parameter
/// changes in `EditParameters`, a new snapshot is created and enqueued. Because it's
/// a value type conforming to `Sendable` and `Equatable`, it can be safely passed
/// across concurrency boundaries and compared to detect no-ops.
nonisolated struct EditSnapshot: Sendable, Equatable, Codable {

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
    let hdrEnabled: Bool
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
        chromaticAberrationBlueShift: Float = -0.5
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
    }
}
