import Foundation

/// Per-band HSL adjustment, applied via L\*a\*b\* rotation matrices in
/// the Color Mix section (foundation only at this stage).
///
/// Values are unit-coded `[-1, +1]`:
/// - `hue` rotates the band's chrominance vector (negative = toward the
///   previous band on the wheel, positive = toward the next).
/// - `saturation` scales the magnitude of the chrominance vector;
///   `-1` = monochrome, `+1` ≈ 2× saturation.
/// - `luminance` lifts or darkens the band's lightness.
///
/// All three at `0` = identity. The pipeline composite skips
/// identity-only adjustments entirely.
nonisolated struct HSLAdjustment: Sendable, Equatable, Codable {
    var hue: Float
    var saturation: Float
    var luminance: Float

    nonisolated static let identity = HSLAdjustment(hue: 0, saturation: 0, luminance: 0)

    var isIdentity: Bool {
        abs(hue) < 1e-4 && abs(saturation) < 1e-4 && abs(luminance) < 1e-4
    }
}

/// The eight color bands the editor exposes.
///
/// The wheel positions match
/// what mainstream editors converge on (Lightroom, Capture One,
/// Darkroom) — eight bins of 45° each on the color wheel, anchored at
/// the primaries and secondaries.
nonisolated enum HSLBand: String, CaseIterable, Sendable, Codable {
    case red
    case orange
    case yellow
    case green
    case aqua
    case blue
    case purple
    case magenta

    /// Center hue in degrees on the color wheel (0° = red, 90° = yellow,
    /// 180° = green, 270° = blue, mirroring standard HSL conventions).
    var centerHue: Float {
        switch self {
            case .red: 0
            case .orange: 30
            case .yellow: 60
            case .green: 135
            case .aqua: 195
            case .blue: 240
            case .purple: 285
            case .magenta: 330
        }
    }
}

/// Per-band HSL adjustments.
///
/// The pipeline iterates the bands in band
/// order, applying each non-identity adjustment as a rotation of the
/// L\*a\*b\* (a*, b*) vector restricted to that band's hue window.
///
/// Apple sample reference: *Adjusting the hue of an image* (Accelerate)
/// — the same rotation-matrix approach, generalised across the eight
/// bands.
nonisolated struct HSLAdjustments: Sendable, Equatable, Codable {
    var byBand: [HSLBand: HSLAdjustment]

    nonisolated static let identity = HSLAdjustments(
        byBand: Dictionary(uniqueKeysWithValues: HSLBand.allCases.map { ($0, .identity) })
    )

    var isIdentity: Bool {
        byBand.values.allSatisfy(\.isIdentity)
    }

    subscript(band: HSLBand) -> HSLAdjustment {
        get { byBand[band] ?? .identity }
        set { byBand[band] = newValue }
    }
}
