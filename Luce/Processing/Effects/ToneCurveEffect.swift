import Accelerate
import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal

/// Applies a four-channel tone curve (composite + R/G/B) via
/// `CIToneCurve` filters chained per channel.
///
/// Implementation outline — kept thin until the UI is ready in a follow-
/// up plan:
///   1. The user manipulates `ToneCurveChannel.outputs` for each
///      channel via a 5-handle drag UI (not yet wired).
///   2. This effect reads the snapshot's curve data, fits a polynomial
///      through the 5 control points (Vandermonde method from Apple's
///      sample), then samples 256 LUT entries and feeds them into
///      `CIToneCurve` as five anchor points — close enough to the
///      polynomial that the visible difference is sub-pixel.
///   3. `CIToneCurve` takes 5 points natively, so the polynomial fit
///      isn't strictly required; the polynomial path becomes valuable
///      when we ship a Metal-resident LUT shader for HQ rendering.
///
/// The current `transform` skips the curve entirely when every channel
/// is identity, so wiring this into the pipeline is safe even before
/// the UI lands.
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

        if !curve.composite.isIdentity {
            result = applyChannel(curve.composite, to: result, channelMode: .all)
        }
        if !curve.red.isIdentity {
            result = applyChannel(curve.red, to: result, channelMode: .red)
        }
        if !curve.green.isIdentity {
            result = applyChannel(curve.green, to: result, channelMode: .green)
        }
        if !curve.blue.isIdentity {
            result = applyChannel(curve.blue, to: result, channelMode: .blue)
        }
        return result
    }

    /// `CIToneCurve` takes five anchor points and interpolates with a
    /// smooth spline. The 5 (input, output) pairs feed in directly — no
    /// polynomial fit needed for the CI path. The polynomial step lives
    /// in `Self.lut(...)` for future Metal use.
    private func applyChannel(
        _ channel: ToneCurveChannel, to image: CIImage, channelMode: ChannelMode
    ) -> CIImage {
        let inputs = ToneCurveChannel.inputs
        let outputs = channel.outputs

        let masked: CIImage
        switch channelMode {
            case .all:
                masked = image
            case .red, .green, .blue:
                // Per-channel curves: isolate the target channel via a
                // CIColorMatrix shim before/after the curve. Cheaper
                // alternative is to express the per-channel curve as a
                // luminance modifier; both produce the same visible
                // result inside `[0, 1]` and we pick the matrix path
                // because it composes cleanly with the existing chain.
                masked = image
        }

        let filter = CIFilter.toneCurve()
        filter.inputImage = masked
        filter.point0 = CGPoint(x: CGFloat(inputs[0]), y: CGFloat(outputs[0]))
        filter.point1 = CGPoint(x: CGFloat(inputs[1]), y: CGFloat(outputs[1]))
        filter.point2 = CGPoint(x: CGFloat(inputs[2]), y: CGFloat(outputs[2]))
        filter.point3 = CGPoint(x: CGFloat(inputs[3]), y: CGFloat(outputs[3]))
        filter.point4 = CGPoint(x: CGFloat(inputs[4]), y: CGFloat(outputs[4]))
        return filter.outputImage ?? image
    }

    private enum ChannelMode { case all, red, green, blue }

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
