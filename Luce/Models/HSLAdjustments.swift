import Foundation

/// Per-band HSL adjustment, applied as L\*a\*b\* rotation matrices in
/// the Color Mix section. Values are unit-coded `[-1, +1]`:
/// - `hue`: rotates the band's chrominance vector (− toward previous
///   band on the wheel, + toward next).
/// - `saturation`: scales the chrominance vector; `-1` = monochrome,
///   `+1` ≈ 2× saturation.
/// - `luminance`: lifts or darkens the band.
///
/// All three at `0` = identity; the pipeline composite skips identity.
nonisolated struct HSLAdjustment: Sendable, Equatable, Codable {
    var hue: Float
    var saturation: Float
    var luminance: Float

    nonisolated static let identity = HSLAdjustment(hue: 0, saturation: 0, luminance: 0)

    var isIdentity: Bool {
        abs(hue) < 1e-4 && abs(saturation) < 1e-4 && abs(luminance) < 1e-4
    }
}

/// Eight 45° bins anchored at the primaries and secondaries — the
/// convention Lightroom, Capture One, and Darkroom share.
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

/// Per-band HSL adjustments. The pipeline iterates the bands and
/// applies each non-identity adjustment as a rotation of the L\*a\*b\*
/// `(a*, b*)` vector restricted to that band's hue window. See Apple
/// sample *Adjusting the hue of an image* (Accelerate) for the
/// single-band rotation-matrix approach this generalises.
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
