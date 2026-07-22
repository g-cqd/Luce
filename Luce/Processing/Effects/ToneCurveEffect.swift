import Accelerate
import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal

/// Applies a four-channel tone curve (composite + independent R/G/B).
///
/// - The **composite** curve rides `CIToneCurve`'s five native anchor
///   points (one spline applied to R, G, and B equally).
/// - The **per-channel** curves ride a single `CIColorCurves` pass whose
///   256-entry transfer functions are sampled from a Vandermonde
///   polynomial fit through each channel's five control points (the same
///   fit reserved in `Self.lut(...)` for a future Metal-resident LUT
///   shader). `CIColorCurves` maps each channel independently, so a
///   red-only curve leaves green and blue untouched — unlike a naive
///   per-channel `CIToneCurve`, which shares one spline across R/G/B.
///
/// `transform` short-circuits per channel on identity, so an untouched
/// curve costs nothing, and `isActive` keeps the whole effect out of the
/// pipeline until the user edits the curve in the Color panel.
///
nonisolated struct ToneCurveEffect: CoreImageEffect {
    let name = "ToneCurve"

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        !snapshot.toneCurve.isIdentity
    }

    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        let curve = snapshot.toneCurve
        var result = image

        // Composite (RGB) curve: one 5-point spline applied identically to
        // every channel — exactly what `CIToneCurve` does natively.
        if !curve.composite.isIdentity {
            result = Self.applyComposite(curve.composite, to: result)
        }

        // Per-channel R/G/B curves in a single `CIColorCurves` pass. This is
        // the correctness fix over a naive per-channel `CIToneCurve`:
        // `CIToneCurve` maps R, G, and B through the *same* spline, so a
        // red-only curve would tint green and blue too. `CIColorCurves`
        // takes an independent transfer function per channel, so each curve
        // touches only its own channel.
        if !curve.red.isIdentity || !curve.green.isIdentity || !curve.blue.isIdentity {
            result = Self.applyPerChannel(curve, to: result)
        }
        return result
    }

    /// Composite curve via `CIToneCurve`'s five native anchor points.
    nonisolated private static func applyComposite(
        _ channel: ToneCurveChannel, to image: CIImage
    ) -> CIImage {
        let inputs = ToneCurveChannel.inputs
        let outputs = channel.outputs
        let filter = CIFilter.toneCurve()
        filter.inputImage = image
        filter.point0 = CGPoint(x: CGFloat(inputs[0]), y: CGFloat(outputs[0]))
        filter.point1 = CGPoint(x: CGFloat(inputs[1]), y: CGFloat(outputs[1]))
        filter.point2 = CGPoint(x: CGFloat(inputs[2]), y: CGFloat(outputs[2]))
        filter.point3 = CGPoint(x: CGFloat(inputs[3]), y: CGFloat(outputs[3]))
        filter.point4 = CGPoint(x: CGFloat(inputs[4]), y: CGFloat(outputs[4]))
        return filter.outputImage ?? image
    }

    /// Independent per-channel curves via `CIColorCurves`. Each channel's
    /// 256-entry transfer function is sampled from the same Vandermonde
    /// polynomial fit reserved for the future Metal LUT path
    /// (`Self.lut(for:)`), so the CI and Metal paths stay visually
    /// identical. Runs in the pipeline's working colour space so the
    /// per-channel pass matches the composite pass's treatment.
    nonisolated private static func applyPerChannel(
        _ curve: ToneCurveData, to image: CIImage
    ) -> CIImage {
        let sampleCount = 256
        let redLUT = lut(for: curve.red)
        let greenLUT = lut(for: curve.green)
        let blueLUT = lut(for: curve.blue)

        var packed: [Float] = []
        packed.reserveCapacity(sampleCount * 3)
        for i in 0..<sampleCount {
            packed.append(redLUT[i])
            packed.append(greenLUT[i])
            packed.append(blueLUT[i])
        }
        let curvesData = packed.withUnsafeBufferPointer { Data(buffer: $0) }

        let filter = CIFilter.colorCurves()
        filter.inputImage = image
        filter.curvesData = curvesData
        filter.curvesDomain = CIVector(x: 0, y: 1)
        filter.colorSpace = MetalContext.workingColorSpace
        return filter.outputImage ?? image
    }

    // MARK: - Polynomial LUT (kept for future Metal LUT path)

    /// Samples a 256-entry LUT by fitting a 4th-degree polynomial through
    /// the 5 control points (Vandermonde method, as in Apple's *Applying
    /// tone curve adjustments to images* sample). Currently unused by the
    /// CI path; reserved for a future Metal shader that samples a
    /// `R8Unorm` LUT texture directly.
    nonisolated static func lut(for channel: ToneCurveChannel) -> [Float] {
        let coefficients = vandermondeCoefficients(
            xs: ToneCurveChannel.inputs,
            ys: channel.outputs
        )
        var out = [Float](repeating: 0, count: 256)
        for i in 0..<256 {
            let x = Float(i) / 255.0
            out[i] = evaluatePolynomial(coefficients: coefficients, x: x)
                .clamped(to: 0...1)
        }
        return out
    }

    /// Vandermonde-method polynomial fit.
    ///
    /// Hand-rolled Gaussian elimination with partial pivoting on the n×n
    /// Vandermonde matrix. The tone curve has a fixed n = 5, so the cost
    /// is trivially small (≤ 75 mul-adds, single allocation) and the math
    /// is independent of the CLAPACK / LAPACK interface — which avoids
    /// the iOS 16.4 `sgesv_` deprecation and the `ACCELERATE_NEW_LAPACK`
    /// build-flag migration that the modern Accelerate LAPACK requires.
    ///
    /// Returns `[Float](repeating: 0, count: n)` if the system is
    /// singular (would only happen with duplicate xs); callers should
    /// ensure distinct control-point x-values.
    nonisolated private static func vandermondeCoefficients(
        xs: [Float], ys: [Float]
    ) -> [Float] {
        let n = xs.count
        // Augmented matrix [V | y], row-major, n × (n + 1).
        var a = [Float](repeating: 0, count: n * (n + 1))
        for row in 0..<n {
            var power: Float = 1
            for col in 0..<n {
                a[row * (n + 1) + col] = power
                power *= xs[row]
            }
            a[row * (n + 1) + n] = ys[row]
        }

        // Forward elimination with partial pivoting.
        for col in 0..<n {
            // Find the pivot row (largest absolute value in this column,
            // at or below the diagonal).
            var pivotRow = col
            var pivotMag = abs(a[col * (n + 1) + col])
            for r in (col + 1)..<n {
                let mag = abs(a[r * (n + 1) + col])
                if mag > pivotMag {
                    pivotMag = mag
                    pivotRow = r
                }
            }
            guard pivotMag > 1e-9 else {
                // Singular system — duplicate xs or degenerate fit.
                return [Float](repeating: 0, count: n)
            }
            if pivotRow != col {
                for c in col...n {
                    let tmp = a[col * (n + 1) + c]
                    a[col * (n + 1) + c] = a[pivotRow * (n + 1) + c]
                    a[pivotRow * (n + 1) + c] = tmp
                }
            }
            // Eliminate the pivot column from every row below.
            let pivot = a[col * (n + 1) + col]
            for r in (col + 1)..<n {
                let factor = a[r * (n + 1) + col] / pivot
                guard factor != 0 else { continue }
                for c in col...n {
                    a[r * (n + 1) + c] -= factor * a[col * (n + 1) + c]
                }
            }
        }

        // Back substitution.
        var coefficients = [Float](repeating: 0, count: n)
        for row in stride(from: n - 1, through: 0, by: -1) {
            var value = a[row * (n + 1) + n]
            for col in (row + 1)..<n {
                value -= a[row * (n + 1) + col] * coefficients[col]
            }
            coefficients[row] = value / a[row * (n + 1) + row]
        }
        return coefficients
    }

    nonisolated private static func evaluatePolynomial(
        coefficients: [Float], x: Float
    ) -> Float {
        var result: Float = 0
        var power: Float = 1
        for c in coefficients {
            result += c * power
            power *= x
        }
        return result
    }
}

extension Float {
    fileprivate nonisolated func clamped(to r: ClosedRange<Float>) -> Float {
        min(max(self, r.lowerBound), r.upperBound)
    }
}
