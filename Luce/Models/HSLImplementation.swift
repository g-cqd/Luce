import Foundation

/// `HSLEffect` rendering strategy, surfaced in Pipeline Settings so
/// users can A/B perf vs determinism vs quality on real images. All
/// three paths consume the same `HSLAdjustments` data.
///
/// - ``colorCube``: bake the 8 bands into a 16³ RGBA LUT once per
///   snapshot, sample via `CIFilter.colorCubeWithColorSpace()`. One CI
///   pass after the bake, GPU-resident sampling, sub-ms per frame.
///   Recommended default.
/// - ``labRotation``: average all band deltas into one global
///   `(hue, sat, luma)` shift applied via `CIHueAdjust` +
///   `CIColorControls`. Cheapest and most deterministic but loses
///   per-band locality — non-uniform configurations diverge from the
///   other two paths. Kept as a transparent stock-filter reference.
/// - ``metalKernel``: per-pixel HSL inside a `CIColorKernel` authored
///   in CIKL and compiled to Metal at runtime. Same band math as the
///   cube path with Gaussian weights and no LUT quantisation. The
///   CIKL source is a Swift string literal — no separate shader file.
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
