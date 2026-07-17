import Foundation

/// RAW development settings applied via `CIRAWFilter` re-decode.
/// Operates on the raw sensor data before demosaicing and tone mapping,
/// so exposure recovery / WB / NR are higher quality than any
/// post-process adjustment.
///
/// Changes trigger a ~50-200 ms re-decode (not a real-time Metal pass).
/// Draft mode is used during slider drag for responsiveness.
nonisolated struct RAWDevelopSettings: Sendable, Equatable, Codable {
    // MARK: - Exposure & Tone

    /// EV bias additive on top of the DNG `BaselineExposure` tag.
    /// `CIRAWFilter` is scene-linear so highlight recovery is real.
    var exposure: Float = 0

    /// Global tone curve amount (0 = linear, 1 = full S-curve).
    /// Controls Apple's semantic ProRAW tone mapping.
    var boostAmount: Float = 1.0

    /// Shadow boost (0…2). Only effective when `boostAmount > 0`.
    var boostShadowAmount: Float = 1.0

    /// Black-point bias subtracted from shadows (-1…1).
    var shadowBias: Float = 0

    /// 0 = SDR, 1 = default EDR, 2 = max EDR.
    var edrAmount: Float = 0

    // MARK: - White Balance

    /// WB color temperature in Kelvin. `nil` = as-shot from EXIF.
    /// Applied before demosaicing so extreme shifts don't produce
    /// colour-maze artifacts.
    var temperature: Float? = nil

    /// WB green-magenta tint. `nil` = as-shot from EXIF.
    var tint: Float? = nil

    // MARK: - Noise Reduction

    /// Luminance NR (0…1). Uses the DNG NoiseProfile for per-ISO
    /// calibrated denoising.
    var noiseReduction: Float = 0.5

    /// Color noise reduction (0…1).
    var colorNoiseReduction: Float = 0.5

    // MARK: - Sharpening & Detail

    /// Output sharpening (0…1), demosaicing-aware.
    var sharpness: Float = 0.5

    /// Micro-contrast detail (-1…1).
    var detail: Float = 0

    /// Local edge contrast (0…1) during demosaicing — distinct from
    /// post-process clarity because it has access to per-channel
    /// sensor data.
    var rawContrast: Float? = nil

    // MARK: - Tone Mapping

    /// Apple's local tone mapping / Smart HDR strength (0…1). `nil` =
    /// filter default (1.0 for ProRAW, 0.0 for standard DNG).
    var localToneMap: Float? = nil

    // MARK: - Correction & Recovery

    /// Lens profile correction. `nil` = filter default. Only effective
    /// when `isLensCorrectionSupported`.
    var lensCorrectionEnabled: Bool? = nil

    /// Moiré reduction for Bayer patterns (0…1).
    var moireReduction: Float = 0

    /// Disable for wide-gamut P3/Rec.2020 workflows. Default `true`.
    var gamutMappingEnabled: Bool = true

    /// Highlight reconstruction from unclipped channels (iOS 26+).
    /// `nil` = filter default.
    var highlightRecoveryEnabled: Bool? = nil

    // MARK: - Computed

    /// Whether any settings differ from defaults.
    var hasChanges: Bool {
        exposure != 0
            || boostAmount != 1.0
            || boostShadowAmount != 1.0
            || shadowBias != 0
            || edrAmount != 0
            || temperature != nil
            || tint != nil
            || noiseReduction != 0.5
            || colorNoiseReduction != 0.5
            || sharpness != 0.5
            || detail != 0
            || rawContrast != nil
            || localToneMap != nil
            || lensCorrectionEnabled != nil
            || moireReduction != 0
            || !gamutMappingEnabled
            || highlightRecoveryEnabled != nil
    }

    /// Reset all settings to defaults.
    mutating func reset() {
        self = RAWDevelopSettings()
    }
}
