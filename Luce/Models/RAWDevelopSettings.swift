import Foundation

/// RAW-level development settings applied via CIRAWFilter re-decode.
///
/// These adjustments operate on the raw sensor data before demosaicing and tone
/// mapping — fundamentally different from (and superior to) post-process adjustments
/// for exposure recovery, white balance, and noise reduction.
///
/// Changes to these settings trigger a CIRAWFilter re-decode (~50-200ms) rather than
/// a real-time Metal shader pass. Draft mode is used during slider drag for responsiveness.
nonisolated struct RAWDevelopSettings: Sendable, Equatable, Codable {
    // MARK: - Exposure & Tone

    /// Exposure bias in EV, additive on top of the DNG BaselineExposure tag.
    ///
    /// CIRAWFilter operates in scene-linear space, enabling true highlight recovery.
    var exposure: Float = 0

    /// Global tone curve amount (0 = linear response, 1 = full S-curve).
    ///
    /// Controls Apple's semantic tone mapping for ProRAW.
    var boostAmount: Float = 1.0

    /// Shadow boost within the tone curve (0...2, default 1).
    ///
    /// Only effective when boostAmount > 0.
    var boostShadowAmount: Float = 1.0

    /// Black point bias — subtract from shadows (-1...1).
    var shadowBias: Float = 0

    /// Extended dynamic range output (0 = SDR, 1 = default EDR, 2 = max EDR).
    ///
    /// Enables HDR rendering from RAW sensor data on EDR displays.
    var edrAmount: Float = 0

    // MARK: - White Balance

    /// White balance color temperature in Kelvin.
    ///
    /// `nil` = use as-shot from EXIF.
    /// Applied before demosaicing — eliminates color maze artifacts in extreme WB shifts.
    var temperature: Float? = nil

    /// White balance green-magenta tint. `nil` = use as-shot from EXIF.
    var tint: Float? = nil

    // MARK: - Noise Reduction

    /// Luminance noise reduction strength (0...1).
    ///
    /// Uses the DNG NoiseProfile
    /// for per-ISO calibrated denoising — far superior to blind post-process NR.
    var noiseReduction: Float = 0.5

    /// Color noise reduction strength (0...1).
    var colorNoiseReduction: Float = 0.5

    // MARK: - Sharpening & Detail

    /// Output sharpening (0...1).
    ///
    /// Applied with awareness of demosaicing artifacts.
    var sharpness: Float = 0.5

    /// Micro-contrast detail amount (-1...1).
    var detail: Float = 0

    /// RAW-level local edge contrast (0...1).
    ///
    /// Different from post-process clarity —
    /// operates during demosaicing with access to per-channel sensor data.
    var rawContrast: Float? = nil

    // MARK: - Tone Mapping

    /// Apple's local tone mapping / Smart HDR strength (0...1).
    /// `nil` = use CIRAWFilter default (1.0 for ProRAW, 0.0 for standard DNG).
    var localToneMap: Float? = nil

    // MARK: - Correction & Recovery

    /// Lens profile correction (distortion, vignette, lateral CA).
    ///
    /// `nil` = use filter default. Only effective when `isLensCorrectionSupported`.
    var lensCorrectionEnabled: Bool? = nil

    /// Moire artifact reduction for Bayer patterns (0...1).
    var moireReduction: Float = 0

    /// Gamut mapping — prevents out-of-gamut clipping.
    ///
    /// Default true.
    /// Disable for wide-gamut workflows targeting P3/Rec.2020.
    var gamutMappingEnabled: Bool = true

    /// Highlight reconstruction from unclipped channels (iOS 26+).
    /// `nil` = use filter default.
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
