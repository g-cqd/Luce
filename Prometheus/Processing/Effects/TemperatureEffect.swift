import Metal
import simd

/// Applies Bradford chromatic adaptation for color temperature and tint adjustment.
///
/// The full Bradford matrix (Planckian locus → XYZ → LMS scaling → P3) is now
/// precomputed on the CPU in `makeParameters()` and passed as a single `float3x3`.
/// This eliminates ~50 FLOPs per pixel of redundant per-pixel computation.
///
/// Active only when temperature or tint deviates from the source white point.
nonisolated struct TemperatureEffect: SinglePassEffect {
    let name = "Temperature"
    let kernelName = "temperature_kernel"

    private static let neutralTint: Float = 0
    private static let tintRangeUpperBound: Float = 150

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.temperature != snapshot.sourceTemperature
            || snapshot.tint != Self.neutralTint
    }

    func makeParameters(for snapshot: EditSnapshot) -> TemperatureParams {
        let source = snapshot.sourceTemperature
        let target = snapshot.temperature
        let tint = snapshot.tint

        // If source == target, the matrix is identity (no adaptation needed).
        // The isActive check should prevent this, but guard anyway.
        if source == target, tint == Self.neutralTint {
            return TemperatureParams(matrix: matrix_identity_float3x3)
        }

        let matrix = Self.computeAdaptationMatrix(
            sourceKelvin: source,
            targetKelvin: target,
            tint: tint
        )
        return TemperatureParams(matrix: matrix)
    }

    // MARK: - CPU-side Bradford Chromatic Adaptation

    /// Computes the combined P3 RGB → adapted P3 RGB matrix for the given
    /// source and target color temperatures.
    ///
    /// Pipeline: P3_TO_XYZ → Bradford adaptation in XYZ → XYZ_TO_P3
    static func computeAdaptationMatrix(
        sourceKelvin: Float,
        targetKelvin: Float,
        tint: Float = neutralTint
    ) -> simd_float3x3 {
        let srcXY = kelvinToXY(sourceKelvin)
        let srcWhiteXYZ = xyToXYZ(srcXY)

        let dstXY = applyTint(tint, to: kelvinToXY(targetKelvin))
        let dstWhiteXYZ = xyToXYZ(dstXY)

        let adaptXYZ = bradfordAdaptation(srcWhiteXYZ: srcWhiteXYZ, dstWhiteXYZ: dstWhiteXYZ)
        return xyzToP3 * adaptXYZ * p3ToXYZ
    }

    // MARK: - Color Space Matrices

    /// Display P3: linear RGB → XYZ (D65)
    private static let p3ToXYZ = simd_float3x3(columns: (
        SIMD3<Float>(0.4865709, 0.2289746, 0.0000000),
        SIMD3<Float>(0.2656677, 0.6917385, 0.0451134),
        SIMD3<Float>(0.1982173, 0.0792869, 1.0439444)
    ))

    /// XYZ → Display P3 linear RGB
    private static let xyzToP3 = simd_float3x3(columns: (
        SIMD3<Float>( 2.4934969, -0.8294890,  0.0358458),
        SIMD3<Float>(-0.9313836,  1.7626641, -0.0761724),
        SIMD3<Float>(-0.4027108,  0.0236247,  0.9568845)
    ))

    /// Bradford chromatic adaptation matrix (XYZ → LMS)
    private static let mBradford = simd_float3x3(columns: (
        SIMD3<Float>( 0.8951, -0.7502,  0.0389),
        SIMD3<Float>( 0.2664,  1.7135, -0.0685),
        SIMD3<Float>(-0.1614,  0.0367,  1.0296)
    ))

    /// Inverse Bradford matrix (LMS → XYZ)
    private static let mBradfordInv = simd_float3x3(columns: (
        SIMD3<Float>( 0.9869929,  0.4323053, -0.0085287),
        SIMD3<Float>(-0.1470543,  0.5183603,  0.0400428),
        SIMD3<Float>( 0.1599627,  0.0492912,  0.9684867)
    ))

    // MARK: - Planckian Locus Approximation

    /// Converts color temperature (K) to CIE xy chromaticity.
    /// Uses the Hernandez-Andres et al. 1999 approximation. Valid for 2000K–12000K.
    private static func kelvinToXY(_ T: Float) -> SIMD2<Float> {
        let T2 = T * T
        let T3 = T2 * T

        let x: Float
        if T <= 4000 {
            x = -0.2661239e9 / T3 - 0.2343589e6 / T2 + 0.8776956e3 / T + 0.179910
        } else {
            x = -3.0258469e9 / T3 + 2.1070379e6 / T2 + 0.2226347e3 / T + 0.240390
        }

        let x2 = x * x
        let x3 = x2 * x

        let y: Float
        if T <= 2222 {
            y = -1.1063814 * x3 - 1.34811020 * x2 + 2.18555832 * x - 0.20219683
        } else if T <= 4000 {
            y = -0.9549476 * x3 - 1.37418593 * x2 + 2.09137015 * x - 0.16748867
        } else {
            y =  3.0817580 * x3 - 5.87338670 * x2 + 3.75112997 * x - 0.37001483
        }

        return SIMD2(x, y)
    }

    /// Converts CIE xy chromaticity to XYZ with Y = 1 (unit luminance white point).
    private static func xyToXYZ(_ xy: SIMD2<Float>) -> SIMD3<Float> {
        let X = xy.x / xy.y
        let Y: Float = 1.0
        let Z = (1.0 - xy.x - xy.y) / xy.y
        return SIMD3(X, Y, Z)
    }

    /// Computes the Bradford chromatic adaptation matrix from source to destination white point (XYZ).
    private static func bradfordAdaptation(srcWhiteXYZ: SIMD3<Float>, dstWhiteXYZ: SIMD3<Float>) -> simd_float3x3 {
        let srcLMS = mBradford * srcWhiteXYZ
        let dstLMS = mBradford * dstWhiteXYZ

        // Diagonal scaling matrix in cone space
        let scale = simd_float3x3(diagonal: SIMD3(
            dstLMS.x / srcLMS.x,
            dstLMS.y / srcLMS.y,
            dstLMS.z / srcLMS.z
        ))

        return mBradfordInv * scale * mBradford
    }

    /// Approximates a green-magenta shift in CIE 1960 uv space.
    /// Positive tint moves toward magenta, negative toward green.
    private static func applyTint(_ tint: Float, to xy: SIMD2<Float>) -> SIMD2<Float> {
        guard tint != neutralTint else { return xy }

        var uv = xyToUV(xy)
        let normalizedTint = tint / tintRangeUpperBound
        uv.y = max(0.01, uv.y - normalizedTint * 0.015)
        return uvToXY(uv)
    }

    private static func xyToUV(_ xy: SIMD2<Float>) -> SIMD2<Float> {
        let denominator = max(-2 * xy.x + 12 * xy.y + 3, 1e-6)
        let u = (4 * xy.x) / denominator
        let v = (6 * xy.y) / denominator
        return SIMD2(u, v)
    }

    private static func uvToXY(_ uv: SIMD2<Float>) -> SIMD2<Float> {
        let denominator = max(2 * uv.x - 8 * uv.y + 4, 1e-6)
        let x = (3 * uv.x) / denominator
        let y = (2 * uv.y) / denominator
        return SIMD2(x, max(y, 1e-6))
    }
}
