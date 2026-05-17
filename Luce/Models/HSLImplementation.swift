import Foundation

/// Selectable rendering strategy for `HSLEffect`.
///
/// Exposed via the Pipeline Settings sheet so users can A/B perf vs
/// determinism vs quality on real images.
///
/// All three paths read from the same `HSLAdjustments` data; the
/// difference is purely *how* the per-band shifts get applied to
/// pixels.
///
///   - ``colorCube``: bake the 8 bands into a 16³ RGBA LUT once per
///     snapshot via CPU-side bracket-interpolation of band deltas,
///     then sample via `CIFilter.colorCubeWithColorSpace()`. Single
///     CI pass after the bake, GPU-resident sampling, sub-millisecond
///     per frame at slider rate. **Recommended default.**
///   - ``labRotation``: average all 8 bands' deltas into a single
///     `(hue, sat, luma)` shift and apply it globally via
///     `CIHueAdjust` + `CIColorControls`. Cheapest path, most
///     deterministic (all stock filters), but loses per-band locality
///     by design — non-uniform band configurations will visibly
///     differ from the cube and kernel paths. Kept as a transparent
///     stock-filter A/B reference.
///   - ``metalKernel``: per-pixel HSL inside a `CIColorKernel` whose
///     source is authored in CIKL (Core Image Kernel Language) and
///     compiled to Metal by Core Image at runtime. Same band math as
///     the cube path but with Gaussian band weights and no LUT
///     quantization. No separate shader file ships — the CIKL source
///     is a Swift string literal.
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
                "Bake a 16³ LUT once per snapshot. Fast and GPU-resident; recommended default."
            case .labRotation:
                "Average the bands into one global shift via stock CIFilters. Cheap and transparent; loses per-band locality."
            case .metalKernel:
                "Per-pixel CIKL kernel compiled to Metal at runtime. Smoothest band falloff; no LUT quantization."
        }
    }
}
