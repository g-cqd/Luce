import Foundation

nonisolated struct PhotoCapabilities: Sendable, Equatable, Codable {
    var hasRAWSource: Bool = false
    var isProRAW: Bool = false
    var supportsHDRAdjustments: Bool = false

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
    var snapshot: EditSnapshot = .identity

    static let identity = PhotoEdit()

    init(snapshot: EditSnapshot = .identity) {
        self.snapshot = snapshot
    }

    @MainActor
    init(parameters: EditParameters) {
        self.snapshot = EditSnapshot(from: parameters)
    }

    /// Copies every field from `snapshot` into `parameters`.
    ///
    /// When `includedMask` is supplied, only fields whose bit is set in
    /// the mask are copied — fields whose bit is clear retain their
    /// current value on `parameters`. This is how selective preset apply
    /// preserves the target photo's existing values for excluded
    /// settings. Nil (the default) is the legacy "copy everything"
    /// behavior.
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
    }

    /// Re-anchors every Float parameter onto a different baseline.
    ///
    /// Used by diff-mode preset apply: a preset saved against `fromBaseline`
    /// can be re-expressed against `toBaseline` so the user's *delta* from
    /// baseline — "+0.30 exposure, +200 K warmer" — carries across photos
    /// that have different native white balances or exposures.
    ///
    /// Only Float fields are rebased. Boolean toggles (halationEnabled,
    /// hdrEnabled, …) and the grain-mode enum copy absolute, because
    /// their "difference" has no meaningful arithmetic.
    ///
    /// `sourceTemperature` / `sourceHasHDRData` are metadata describing
    /// the source photo and are left on the target's parameters by the
    /// caller, never overwritten by this function.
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
            enabledMask: s.enabledMask
        )
        return PhotoEdit(snapshot: newSnapshot)
    }
}
