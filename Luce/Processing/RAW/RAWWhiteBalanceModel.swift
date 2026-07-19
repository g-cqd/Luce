import Foundation

/// From-scratch native white balance for the Metal RAW engine.
///
/// The DNG color pipeline bakes the *as-shot* neutral into `cameraToWorkingRGB` at
/// parse time. To honor a user temperature/tint the engine recomputes that one matrix
/// on the CPU for a new target neutral; the Metal `raw_develop` kernel is unchanged (it
/// already consumes `m00..m22`).
///
/// Both single- and dual-illuminant profiles are modeled. The single path recomposes
/// `ForwardMatrix · whiteBalance · cameraToReference` directly; the dual path re-runs the
/// reciprocal-temperature interpolation through `DNGParser.dualCameraToWorking`. Only files
/// whose profile is still unmodelable build no model (`DNGParser` stores `nil`) and keep
/// their white-balance edits on the compatibility decoder.
nonisolated struct RAWWhiteBalanceModel: Sendable {
    /// The per-illuminant data needed to rebuild `cameraToWorkingRGB` for a target neutral.
    nonisolated enum Configuration: Sendable {
        /// Single-illuminant profile.
        ///
        /// - `forward`: DNG ForwardMatrix1 (camera reference RGB → XYZ D50 PCS), stored
        ///   exactly as `cameraColorTransforms` composed it so the anchor is byte-exact.
        /// - `cameraToReference`: `inverse(AnalogBalance · CameraCalibration1)`.
        case single(forward: RAWMatrix3x3, cameraToReference: RAWMatrix3x3)

        /// Dual-illuminant profile.
        ///
        /// Carries the whole `DualCalibration` so `cameraToWorking(forTargetNeutral:)` can
        /// re-run the reciprocal-temperature interpolation for a retargeted neutral through
        /// `DNGParser.dualCameraToWorking`. Recomposing at the as-shot neutral reproduces the
        /// parsed matrix bit-for-bit (both go through the identical parser composition).
        case dual(calibration: DualCalibration)
    }

    /// AsShotNeutral (tag 50728): the raw camera neutral recorded in-camera.
    let asShotNeutral: SIMD3<Float>
    /// ColorMatrix1 (tag 50721): XYZ (D50 PCS) → camera reference RGB. Used only through
    /// `cameraNeutral`, whose green-normalization makes its absolute scale irrelevant.
    let colorMatrix: RAWMatrix3x3
    /// The as-shot white-balance point the user's controls are seeded from.
    ///
    /// These correspond to the `CIRAWFilter.neutralTemperature` / `neutralTint` Luce
    /// seeds its custom-WB controls from. `DNGParser` currently derives them natively
    /// from the as-shot neutral; the fields exist so the CIRAWFilter values can be
    /// threaded through later without touching the engine. Byte-exact identity when the
    /// user has not moved temp/tint does not depend on these (the engine short-circuits
    /// to the parsed matrix when no target is set).
    let asShotTemperatureK: Float
    let asShotTint: Float
    let configuration: Configuration

    nonisolated init(
        asShotNeutral: SIMD3<Float>,
        colorMatrix: RAWMatrix3x3,
        asShotTemperatureK: Float,
        asShotTint: Float,
        configuration: Configuration
    ) {
        self.asShotNeutral = asShotNeutral
        self.colorMatrix = colorMatrix
        self.asShotTemperatureK = asShotTemperatureK
        self.asShotTint = asShotTint
        self.configuration = configuration
    }

    /// Rebuilds `cameraToWorkingRGB` so that `targetNeutral` maps to display neutral.
    ///
    /// The single path mirrors `DNGParser.cameraColorTransforms` step for step and the dual
    /// path re-runs `DNGParser.dualCameraToWorking`; either way, passing the original
    /// `asShotNeutral` reproduces the parse-time matrix byte-for-byte (the identity anchor).
    nonisolated func cameraToWorking(
        forTargetNeutral targetNeutral: SIMD3<Float>
    ) throws -> RAWMatrix3x3 {
        switch configuration {
            case .single(let forward, let cameraToReference):
                let referenceNeutral = cameraToReference.applying(
                    to: (targetNeutral.x, targetNeutral.y, targetNeutral.z)
                )
                guard referenceNeutral.0 > 0, referenceNeutral.1 > 0, referenceNeutral.2 > 0 else {
                    throw DNGError.invalidDirectory("the target camera neutral is not positive")
                }
                let whiteBalance = RAWMatrix3x3.diagonal(
                    1 / referenceNeutral.0,
                    1 / referenceNeutral.1,
                    1 / referenceNeutral.2
                )
                let cameraToXYZD50 =
                    forward
                    .multiplied(by: whiteBalance)
                    .multiplied(by: cameraToReference)
                return try DNGParser.outputColorTransforms(cameraToXYZD50: cameraToXYZD50).cameraToWorking
            case .dual(let calibration):
                // The dual solve re-runs the full reciprocal-temperature interpolation for
                // `targetNeutral`; passing the as-shot neutral reproduces the parse-time
                // matrix bit-for-bit (identical parser composition).
                return try DNGParser.dualCameraToWorking(
                    calibration: calibration,
                    cameraNeutral: targetNeutral
                )
        }
    }

    /// The camera reference RGB a neutral surface produces under illuminant
    /// (`temperatureK`, `tint`), normalized so green == 1.
    nonisolated func cameraNeutral(temperatureK: Float, tint: Float) -> SIMD3<Float> {
        let chromaticity = Self.cctToXY(temperatureK: temperatureK, tint: tint)
        let xyz = Self.xyToXYZ(chromaticity)
        let camera = colorMatrix.applying(to: (xyz.x, xyz.y, xyz.z))
        let green = camera.1 == 0 ? 1 : camera.1
        return SIMD3(camera.0 / green, camera.1 / green, camera.2 / green)
    }

    // MARK: - CCT → chromaticity (Kim et al. 2002)

    /// Kim et al. 2002 Planckian-locus approximation of the CIE 1931 chromaticity for a
    /// correlated color temperature, plus a green–magenta `tint` offset taken
    /// perpendicular to the locus in CIE 1960 UCS (a Duv).
    ///
    /// `temperatureK` is clamped to [2000, 25000] K. `tint == 0` returns the exact
    /// locus point. Positive `tint` moves toward green (positive Duv); negative moves
    /// toward magenta. `kTint` converts UI tint units to a Duv and is deliberately a
    /// tunable constant (see `kTint`).
    nonisolated static func cctToXY(temperatureK: Float, tint: Float) -> SIMD2<Float> {
        let temperature = Double(min(max(temperatureK, 2000), 25000))
        let base = planckianXY(temperature)
        guard tint != 0 else {
            return SIMD2(Float(base.x), Float(base.y))
        }

        // Locus tangent by a forward finite difference in CIE 1960 uv, then the unit
        // perpendicular oriented toward +v (the green / positive-Duv side).
        let (u, v) = xyToUV1960(x: base.x, y: base.y)
        let ahead = planckianXY(min(temperature + 1, 25000))
        let (uAhead, vAhead) = xyToUV1960(x: ahead.x, y: ahead.y)
        var tangentU = uAhead - u
        var tangentV = vAhead - v
        let length = (tangentU * tangentU + tangentV * tangentV).squareRoot()
        guard length > 1e-12 else {
            return SIMD2(Float(base.x), Float(base.y))
        }
        tangentU /= length
        tangentV /= length
        var perpendicularU = -tangentV
        var perpendicularV = tangentU
        if perpendicularV < 0 {
            perpendicularU = -perpendicularU
            perpendicularV = -perpendicularV
        }

        let offset = Double(tint) * kTint
        let (x, y) = uvToXY1960(
            u: u + perpendicularU * offset,
            v: v + perpendicularV * offset
        )
        return SIMD2(Float(x), Float(y))
    }

    /// UI-tint → Duv scale. Tuned for Luce's ~±150 tint range (±150 ≈ ±0.015 Duv) and
    /// intentionally isolated so it can be retuned — or negated to swap the
    /// green/magenta polarity — without touching the rest of the pipeline.
    nonisolated static let kTint: Double = 1e-4

    /// Kim et al. 2002 Planckian-locus polynomials for `temperature` in [2000, 25000] K.
    nonisolated private static func planckianXY(_ temperature: Double) -> (x: Double, y: Double) {
        let x: Double
        if temperature <= 4000 {
            x =
                -0.2661239e9 / (temperature * temperature * temperature)
                - 0.2343589e6 / (temperature * temperature)
                + 0.8776956e3 / temperature
                + 0.179910
        } else {
            x =
                -3.0258469e9 / (temperature * temperature * temperature)
                + 2.1070379e6 / (temperature * temperature)
                + 0.2226347e3 / temperature
                + 0.240390
        }
        let y: Double
        if temperature <= 2222 {
            y = -1.1063814 * x * x * x - 1.34811020 * x * x + 2.18555832 * x - 0.20219683
        } else if temperature <= 4000 {
            y = -0.9549476 * x * x * x - 1.37418593 * x * x + 2.09137015 * x - 0.16748867
        } else {
            y = 3.0817580 * x * x * x - 5.87338670 * x * x + 3.75112997 * x - 0.37001483
        }
        return (x, y)
    }

    /// CIE 1931 (x, y) → CIE XYZ with luminance Y normalized to 1.
    nonisolated static func xyToXYZ(_ xy: SIMD2<Float>) -> SIMD3<Float> {
        let y = xy.y == 0 ? Float(1e-6) : xy.y
        return SIMD3(xy.x / y, 1, (1 - xy.x - xy.y) / y)
    }

    nonisolated private static func xyToUV1960(x: Double, y: Double) -> (u: Double, v: Double) {
        let denominator = -2 * x + 12 * y + 3
        return (4 * x / denominator, 6 * y / denominator)
    }

    nonisolated private static func uvToXY1960(u: Double, v: Double) -> (x: Double, y: Double) {
        let denominator = 2 * u - 8 * v + 4
        return (3 * u / denominator, 2 * v / denominator)
    }
}
