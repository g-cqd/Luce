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

    /// Exposure bias in EV, additive on top of the DNG BaselineExposure tag.
    /// CIRAWFilter operates in scene-linear space, enabling true highlight recovery.
    var exposure: Float = 0

    /// White balance color temperature in Kelvin. `nil` = use as-shot from EXIF.
    /// Applied before demosaicing — eliminates color maze artifacts in extreme WB shifts.
    var temperature: Float? = nil

    /// White balance green-magenta tint. `nil` = use as-shot from EXIF.
    var tint: Float? = nil

    /// Luminance noise reduction strength (0...1). Uses the DNG NoiseProfile
    /// for per-ISO calibrated denoising — far superior to blind post-process NR.
    var noiseReduction: Float = 0.5

    /// Color noise reduction strength (0...1).
    var colorNoiseReduction: Float = 0.5

    /// Output sharpening (0...1). Applied with awareness of demosaicing artifacts.
    var sharpness: Float = 0.5

    /// Apple's local tone mapping / Smart HDR strength (0...1).
    /// `nil` = use CIRAWFilter default (1.0 for ProRAW, 0.0 for standard DNG).
    var localToneMap: Float? = nil

    /// Micro-contrast detail amount (-1...1).
    var detail: Float = 0

    /// Whether any settings differ from defaults.
    var hasChanges: Bool {
        exposure != 0
            || temperature != nil
            || tint != nil
            || noiseReduction != 0.5
            || colorNoiseReduction != 0.5
            || sharpness != 0.5
            || localToneMap != nil
            || detail != 0
    }

    /// Reset all settings to defaults.
    mutating func reset() {
        self = RAWDevelopSettings()
    }
}
