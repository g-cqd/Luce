/// DNG OpcodeList `FixVignetteRadial` (opcode ID 3): a pointwise radial gain that
/// corrects lens luminance falloff (vignetting). The 56-byte payload is seven
/// float64 values `[k0, k1, k2, k3, k4, cx, cy]`, where `k0…k4` are the even-power
/// polynomial coefficients and `cx`/`cy` are the optical-center fractions of the
/// active area (each in `[0, 1]`).
///
/// The gain, verified against Adobe's DNG SDK `dng_lens_correction.cpp`
/// (`dng_vignette_radial_function::Evaluate` and
/// `dng_opcode_FixVignetteRadial::Prepare`), is
/// `g = 1 + k0·r² + k1·r⁴ + k2·r⁶ + k3·r⁸ + k4·r¹⁰`, where `r` is the Euclidean
/// distance from the optical center normalized so that `r == 1` at the active
/// area's farthest corner. The corrected value is `v' = v · g`, applied equally to
/// every channel (a luminance vignette).
nonisolated struct DNGFixVignetteRadialOpcode: Equatable, Sendable {
    /// `k0…k4`, the coefficients of `g = 1 + k0·r² + k1·r⁴ + k2·r⁶ + k3·r⁸ + k4·r¹⁰`.
    let coefficients: [Double]
    /// Optical-center horizontal fraction of the active area, in `[0, 1]`.
    let centerH: Double
    /// Optical-center vertical fraction of the active area, in `[0, 1]`.
    let centerV: Double
    /// The opcode's DNG flag word.
    let flags: UInt32

    /// Skip the correction when only a preview is being rendered (DNG opcode flag bit 1).
    nonisolated var skipsPreview: Bool { flags & 2 != 0 }

    /// All coefficients zero ⇒ gain is 1 everywhere. The DNG SDK skips NOP opcodes;
    /// the engine does too, so an all-zero opcode leaves the develop byte-identical.
    nonisolated var isNOP: Bool { coefficients.allSatisfy { $0 == 0 } }

    /// Precomputed optical center (in active-area pixels) and the
    /// center-to-farthest-corner normalization the DNG SDK derives in
    /// `dng_opcode_FixVignetteRadial::Prepare`.
    nonisolated struct RadialGeometry: Equatable, Sendable {
        let centerPixelH: Double
        let centerPixelV: Double
        /// `1 / PixelAspectRatio` — the vertical distance weighting the SDK applies.
        let pixelScaleV: Double
        /// `1 / maxRadius²`, so a squared pixel offset maps straight to `r²`.
        let inverseMaxRadiusSquared: Double
    }

    /// The DNG SDK's normalization for a stage-3 image spanning the active area.
    ///
    /// `bounds` is the active-area rectangle, so the optical center is
    /// `(cx·activeWidth, cy·activeHeight)` in active-local pixels and the maximum
    /// radius is `hypot(maxVerticalDistance·pixelScaleV, maxHorizontalDistance)`.
    ///
    /// `pixelAspectRatio` is 1 for every file the native engine accepts — a non-unit
    /// `DefaultScale` is a `.nonSquarePixels` blocker that routes to the compatibility
    /// decoder — so `pixelScaleV` is 1 in practice; it is kept explicit to mirror the
    /// SDK exactly.
    nonisolated func geometry(
        activeWidth: Double,
        activeHeight: Double,
        pixelAspectRatio: Double = 1
    ) -> RadialGeometry {
        let pixelScaleV = 1 / pixelAspectRatio
        let centerPixelH = centerH * activeWidth
        let centerPixelV = centerV * activeHeight
        let maxHorizontal = max(abs(centerPixelH), abs(centerPixelH - activeWidth))
        let maxVertical = max(abs(centerPixelV), abs(centerPixelV - activeHeight)) * pixelScaleV
        let maxRadiusSquared = maxHorizontal * maxHorizontal + maxVertical * maxVertical
        return RadialGeometry(
            centerPixelH: centerPixelH,
            centerPixelV: centerPixelV,
            pixelScaleV: pixelScaleV,
            inverseMaxRadiusSquared: maxRadiusSquared > 0 ? 1 / maxRadiusSquared : 0
        )
    }

    /// The radial gain at an active-area-local pixel-center coordinate.
    ///
    /// Mirrors the GPU kernel and the DNG SDK's `Evaluate` (Horner in `r²`). Used by
    /// the engine's CPU-side parameter build and as the tests' oracle.
    nonisolated func gain(
        activeLocalX: Double,
        activeLocalY: Double,
        activeWidth: Double,
        activeHeight: Double,
        pixelAspectRatio: Double = 1
    ) -> Double {
        let geometry = geometry(
            activeWidth: activeWidth,
            activeHeight: activeHeight,
            pixelAspectRatio: pixelAspectRatio
        )
        let deltaH = activeLocalX - geometry.centerPixelH
        let deltaV = (activeLocalY - geometry.centerPixelV) * geometry.pixelScaleV
        let radiusSquared =
            (deltaH * deltaH + deltaV * deltaV) * geometry.inverseMaxRadiusSquared
        var sum = 0.0
        for coefficient in coefficients.reversed() {
            sum = radiusSquared * (coefficient + sum)
        }
        return 1 + sum
    }
}
