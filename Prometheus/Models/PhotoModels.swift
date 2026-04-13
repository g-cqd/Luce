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

    @MainActor
    func apply(to parameters: EditParameters) {
        parameters.proRAWEnabled = snapshot.proRAWEnabled
        parameters.rawExposure = snapshot.rawExposure
        parameters.rawTemperatureEnabled = snapshot.rawTemperatureEnabled
        parameters.rawTemperature = snapshot.rawTemperature
        parameters.rawTint = snapshot.rawTint
        parameters.rawNoiseReduction = snapshot.rawNoiseReduction
        parameters.rawColorNoiseReduction = snapshot.rawColorNoiseReduction
        parameters.rawSharpness = snapshot.rawSharpness
        parameters.rawDetail = snapshot.rawDetail
        parameters.rawLocalToneMap = snapshot.rawLocalToneMap
        parameters.rawBoostAmount = snapshot.rawBoostAmount
        parameters.rawBoostShadowAmount = snapshot.rawBoostShadowAmount
        parameters.rawShadowBias = snapshot.rawShadowBias
        parameters.rawContrast = snapshot.rawContrast
        parameters.rawEDRAmount = snapshot.rawEDRAmount
        parameters.rawMoireReduction = snapshot.rawMoireReduction
        parameters.rawLensCorrectionEnabled = snapshot.rawLensCorrectionEnabled
        parameters.rawGamutMappingEnabled = snapshot.rawGamutMappingEnabled
        parameters.rawHighlightRecoveryEnabled = snapshot.rawHighlightRecoveryEnabled
        parameters.exposure = snapshot.exposure
        parameters.brightness = snapshot.brightness
        parameters.highlights = snapshot.highlights
        parameters.shadows = snapshot.shadows
        parameters.temperature = snapshot.temperature
        parameters.tint = snapshot.tint
        parameters.whites = snapshot.whites
        parameters.blacks = snapshot.blacks
        parameters.contrast = snapshot.contrast
        parameters.saturation = snapshot.saturation
        parameters.vibrance = snapshot.vibrance
        parameters.halationEnabled = snapshot.halationEnabled
        parameters.halation = snapshot.halation
        parameters.clarity = snapshot.clarity
        parameters.texture = snapshot.texture
        parameters.hdrEnabled = snapshot.hdrEnabled
        parameters.hdrIntensity = snapshot.hdrIntensity
        parameters.blackAndWhiteEnabled = snapshot.blackAndWhiteEnabled
        parameters.vignetteIntensity = snapshot.vignetteIntensity
        parameters.vignetteMidpoint = snapshot.vignetteMidpoint
        parameters.vignetteRoundness = snapshot.vignetteRoundness
        parameters.vignetteFeather = snapshot.vignetteFeather
        parameters.vignetteHighlightPriority = snapshot.vignetteHighlightPriority
        parameters.grainNoiseMode = snapshot.grainNoiseMode
        parameters.grainIntensity = snapshot.grainIntensity
        parameters.grainSize = snapshot.grainSize
        parameters.grainRoughness = snapshot.grainRoughness
        parameters.grainColorAmount = snapshot.grainColorAmount
        parameters.grainLuminanceBias = snapshot.grainLuminanceBias
        parameters.chromaticAberrationIntensity = snapshot.chromaticAberrationIntensity
        parameters.chromaticAberrationRedShift = snapshot.chromaticAberrationRedShift
        parameters.chromaticAberrationBlueShift = snapshot.chromaticAberrationBlueShift
    }
}
