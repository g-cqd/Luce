import Foundation

/// A validated DNG ProfileToneCurve sampled exactly like Adobe's reference renderer.
///
/// DNG stores x/y control points. The reference SDK solves a natural cubic spline,
/// samples 4,096 equal intervals, then linearly interpolates that table per pixel.
nonisolated struct DNGProfileToneCurve: Equatable, Sendable {
    nonisolated static let intervalCount = 4_096

    let pointCount: Int
    let lookupTable: [Float]

    nonisolated init(validatedCoordinates coordinates: [Float]) {
        pointCount = coordinates.count / 2
        let x = stride(from: 0, to: coordinates.count, by: 2).map {
            Double(coordinates[$0])
        }
        let y = stride(from: 1, to: coordinates.count, by: 2).map {
            Double(coordinates[$0])
        }
        let slopes = Self.solveNaturalSpline(x: x, y: y)
        lookupTable = (0...Self.intervalCount).map { index in
            Float(
                Self.evaluateSpline(
                    at: Double(index) / Double(Self.intervalCount),
                    x: x,
                    y: y,
                    slopes: slopes
                ))
        }
    }

    /// Matches `dng_1d_table::Interpolate`, including endpoint clamping.
    nonisolated func value(at input: Float) -> Float {
        let clampedInput = input.isFinite ? min(max(input, 0), 1) : 0
        let position = clampedInput * Float(Self.intervalCount)
        let lower = CheckedFloatCast.toInt(position, clampingTo: 0...Self.intervalCount)
        let upper = min(lower + 1, Self.intervalCount)
        let fraction = position - Float(lower)
        return lookupTable[lower] + (lookupTable[upper] - lookupTable[lower]) * fraction
    }

    /// Applies Adobe's baseline RGB tone rule: curve the minimum and maximum
    /// channels, then place the middle channel at the same relative position.
    nonisolated func applyingHuePreservingly(to rgb: [Float]) -> [Float] {
        guard rgb.count >= 3 else { return rgb }
        let pinned = rgb.prefix(3).map { min(max($0, 0), 1) }
        guard let minimum = pinned.min(), let maximum = pinned.max() else { return rgb }
        if maximum == minimum {
            let mapped = value(at: minimum)
            return [mapped, mapped, mapped]
        }

        let mappedMinimum = value(at: minimum)
        let mappedMaximum = value(at: maximum)
        let scale = (mappedMaximum - mappedMinimum) / (maximum - minimum)
        return pinned.map { mappedMinimum + ($0 - minimum) * scale }
    }

    /// Port of `dng_spline_solver::Solve`: C0/C1/C2-continuous with zero
    /// second derivative at both endpoints.
    nonisolated private static func solveNaturalSpline(x: [Double], y: [Double]) -> [Double] {
        let count = x.count
        var slopes = [Double](repeating: 0, count: count)
        var a = x[1] - x[0]
        var b = (y[1] - y[0]) / a
        slopes[0] = b

        if count > 2 {
            for index in 2..<count {
                let c = x[index] - x[index - 1]
                let d = (y[index] - y[index - 1]) / c
                slopes[index - 1] = (b * c + d * a) / (a + c)
                a = c
                b = d
            }
        }
        slopes[count - 1] = 2 * b - slopes[count - 2]
        slopes[0] = 2 * slopes[0] - slopes[1]

        guard count > 2 else { return slopes }
        var e = [Double](repeating: 0, count: count)
        var f = [Double](repeating: 0, count: count)
        var g = [Double](repeating: 0, count: count)
        f[0] = 0.5
        e[count - 1] = 0.5
        g[0] = 0.75 * (slopes[0] + slopes[1])
        g[count - 1] = 0.75 * (slopes[count - 2] + slopes[count - 1])

        for index in 1..<(count - 1) {
            a = (x[index + 1] - x[index - 1]) * 2
            e[index] = (x[index + 1] - x[index]) / a
            f[index] = (x[index] - x[index - 1]) / a
            g[index] = 1.5 * slopes[index]
        }
        for index in 1..<count {
            a = 1 - f[index - 1] * e[index]
            if index != count - 1 { f[index] /= a }
            g[index] = (g[index] - g[index - 1] * e[index]) / a
        }
        for index in stride(from: count - 2, through: 0, by: -1) {
            g[index] -= f[index] * g[index + 1]
        }
        return g
    }

    nonisolated private static func evaluateSpline(
        at input: Double,
        x: [Double],
        y: [Double],
        slopes: [Double]
    ) -> Double {
        if input <= x[0] { return y[0] }
        if input >= x[x.count - 1] { return y[y.count - 1] }

        var lower = 1
        var upper = x.count - 1
        while upper > lower {
            let middle = (lower + upper) >> 1
            if input == x[middle] { return y[middle] }
            if input > x[middle] {
                lower = middle + 1
            } else {
                upper = middle
            }
        }

        let index = lower
        let width = x[index] - x[index - 1]
        let towardUpper = (input - x[index - 1]) / width
        let towardLower = (x[index] - input) / width
        return
            (y[index - 1] * (2 - towardLower + towardUpper)
            + slopes[index - 1] * width * towardUpper) * towardLower * towardLower
            + (y[index] * (2 - towardUpper + towardLower)
                - slopes[index] * width * towardLower) * towardUpper * towardUpper
    }
}

/// Fixed linear RIMM/ROMM D50 to Extended Linear Display P3 transform.
nonisolated enum RAWColorSpace {
    nonisolated static let rimmToWorkingRGB = RAWMatrix3x3(
        m00: 1.632_489_4, m01: -0.379_790_9, m02: -0.252_847_2,
        m10: -0.153_778_84, m11: 1.166_803_4, m12: -0.012_947_206,
        m20: 0.010_397_216, m21: -0.062_812_775, m22: 1.052_150_2
    )
}
