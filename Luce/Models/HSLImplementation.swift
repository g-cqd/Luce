import Foundation

/// Selectable rendering strategy for `HSLEffect`.
///
/// Exposed via the
/// Pipeline Settings sheet so users can A/B perf vs determinism vs
/// quality on real images.
///
/// All three paths read from the same `HSLAdjustments` data; the
/// difference is purely *how* the per-band shifts get applied to
/// pixels.
///
///   - ``colorCube``: bake the 8 bands into a 16³ RGBA LUT once per
///     snapshot, then sample via `CIFilter.colorCubeWithColorSpace()`.
///     Single CI pass, GPU-resident, sub-millisecond per frame after
///     the LUT bake. **Recommended default.**
///   - ``labRotation``: convert RGB → L\*a\*b\*, apply per-band
///     `CIColorMatrix` rotations restricted to each hue wedge, convert
///     back. ~9 extra CI render stages — slower, more transparent
///     math, matches Apple's *Adjusting the hue of an image*
///     Accelerate sample.
///   - ``metalKernel``: per-pixel HSL transform inside a
///     `CIColorKernel` Metal shader. Highest perf at scale, full
///     per-pixel control, adds a shader file.
nonisolated enum HSLImplementation: String, CaseIterable, Sendable, Codable, Identifiable {
    case colorCube
    case labRotation
    case metalKernel

    var id: String { rawValue }

    nonisolated var displayName: String {
        switch self {
            case .colorCube: "Color Cube (LUT)"
            case .labRotation: "L*a*b* Rotation"
            case .metalKernel: "Metal Kernel"
        }
    }

    /// User-facing one-liner used in the Pipeline Settings picker.
    nonisolated var summary: String {
        switch self {
            case .colorCube:
                "Bake an LUT once per snapshot. Fast and GPU-resident; recommended default."
            case .labRotation:
                "Chain per-band L*a*b* rotations. Transparent math, measurably slower."
            case .metalKernel:
                "Per-pixel Metal shader. Best perf at scale; needs a hand-tuned kernel."
        }
    }
}
