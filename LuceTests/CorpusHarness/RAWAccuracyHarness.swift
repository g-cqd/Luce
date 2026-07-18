import Foundation

/// Color-accuracy machinery for RAW develop validation: CIEDE2000 plus a linear-RGB → CIELAB path.
///
/// This is the reusable core behind a future ColorChecker-based ΔE gate. It is exercised today on
/// known-answer cases — the published CIEDE2000 test vectors (Sharma, Wu, Dalal 2005) and a small
/// synthetic DNG whose native Metal develop is compared against a deterministic CPU reference — so
/// the machinery exists and is trusted before any real-camera ΔE is measured. No real-camera ΔE is
/// fabricated here.
nonisolated enum RAWAccuracyHarness {
    /// A CIELAB color.
    nonisolated struct Lab: Equatable, Sendable {
        let l: Double
        let a: Double
        let b: Double
    }

    /// The CIEDE2000 total color difference between two CIELAB colors.
    ///
    /// A direct port of the reference formulation (Sharma, Wu, Dalal 2005) with all weighting
    /// factors set to 1. Validated against the paper's published test vectors.
    nonisolated static func deltaE2000(_ reference: Lab, _ sample: Lab) -> Double {
        let kL = 1.0
        let kC = 1.0
        let kH = 1.0

        let c1 = (reference.a * reference.a + reference.b * reference.b).squareRoot()
        let c2 = (sample.a * sample.a + sample.b * sample.b).squareRoot()
        let cBar = (c1 + c2) / 2
        let cBar7 = pow(cBar, 7)
        let g = 0.5 * (1 - (cBar7 / (cBar7 + pow(25.0, 7))).squareRoot())

        let a1p = (1 + g) * reference.a
        let a2p = (1 + g) * sample.a
        let c1p = (a1p * a1p + reference.b * reference.b).squareRoot()
        let c2p = (a2p * a2p + sample.b * sample.b).squareRoot()
        let h1p = hueDegrees(reference.b, a1p)
        let h2p = hueDegrees(sample.b, a2p)

        let deltaLp = sample.l - reference.l
        let deltaCp = c2p - c1p

        var deltahp = 0.0
        if c1p * c2p != 0 {
            var diff = h2p - h1p
            if diff > 180 { diff -= 360 } else if diff < -180 { diff += 360 }
            deltahp = diff
        }
        let deltaHp = 2 * (c1p * c2p).squareRoot() * sin(radians(deltahp / 2))

        let lBarp = (reference.l + sample.l) / 2
        let cBarp = (c1p + c2p) / 2

        var hBarp = h1p + h2p
        if c1p * c2p != 0 {
            if abs(h1p - h2p) <= 180 {
                hBarp = (h1p + h2p) / 2
            } else if h1p + h2p < 360 {
                hBarp = (h1p + h2p + 360) / 2
            } else {
                hBarp = (h1p + h2p - 360) / 2
            }
        }

        let t =
            1 - 0.17 * cos(radians(hBarp - 30)) + 0.24 * cos(radians(2 * hBarp))
            + 0.32 * cos(radians(3 * hBarp + 6)) - 0.20 * cos(radians(4 * hBarp - 63))
        let deltaTheta = 30 * exp(-pow((hBarp - 275) / 25, 2))
        let rc = 2 * (pow(cBarp, 7) / (pow(cBarp, 7) + pow(25.0, 7))).squareRoot()
        let sl =
            1 + (0.015 * pow(lBarp - 50, 2)) / (20 + pow(lBarp - 50, 2)).squareRoot()
        let sc = 1 + 0.045 * cBarp
        let sh = 1 + 0.015 * cBarp * t
        let rt = -sin(radians(2 * deltaTheta)) * rc

        let termL = deltaLp / (kL * sl)
        let termC = deltaCp / (kC * sc)
        let termH = deltaHp / (kH * sh)
        return (termL * termL + termC * termC + termH * termH + rt * termC * termH).squareRoot()
    }

    /// Converts scene-linear Display P3 RGB (the native RAW develop output space) to CIELAB (D65).
    nonisolated static func labFromLinearDisplayP3(_ rgb: SIMD3<Double>) -> Lab {
        // Linear Display-P3 (D65) → CIE XYZ (D65).
        let x = 0.486_570_9 * rgb.x + 0.265_667_7 * rgb.y + 0.198_217_3 * rgb.z
        let y = 0.228_974_6 * rgb.x + 0.691_738_5 * rgb.y + 0.079_286_9 * rgb.z
        let z = 0.045_113_4 * rgb.y + 1.043_944_4 * rgb.z
        return labFromXYZ(SIMD3(x, y, z))
    }

    /// Converts CIE XYZ (D65) to CIELAB.
    nonisolated static func labFromXYZ(_ xyz: SIMD3<Double>) -> Lab {
        let xn = 0.950_47
        let yn = 1.0
        let zn = 1.088_83
        let fx = labF(max(0, xyz.x) / xn)
        let fy = labF(max(0, xyz.y) / yn)
        let fz = labF(max(0, xyz.z) / zn)
        return Lab(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    private nonisolated static func labF(_ t: Double) -> Double {
        let delta = 6.0 / 29.0
        if t > delta * delta * delta { return cbrt(t) }
        return t / (3 * delta * delta) + 4.0 / 29.0
    }

    private nonisolated static func hueDegrees(_ b: Double, _ aPrime: Double) -> Double {
        if b == 0 && aPrime == 0 { return 0 }
        let degrees = atan2(b, aPrime) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    private nonisolated static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
}
