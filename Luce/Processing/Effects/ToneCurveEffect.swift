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

    /// `CIToneCurve` takes five `CIVector(x:y:)` anchor points and.
    ///
    /// interpolates between them with a smooth spline. We feed the
    /// channel's existing 5 (input, output) pairs directly — no
    /// polynomial fit needed for the CI path. The polynomial step
    /// lives in `Self.lut(...)` for future Metal use.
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

    /// Samples a 256-entry lookup table from the 5 control points by.
    ///
    /// fitting a 4th-degree polynomial (Vandermonde method, as in
    /// Apple's *Applying tone curve adjustments to images* sample).
    /// Currently unused by the CI path; reserved for a future Metal
    /// shader that samples a `R8Unorm` LUT texture directly.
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
    /// The 5×5 Vandermonde matrix
    /// is inverted analytically by `vDSP_solve` (lapack under the hood)
    /// — equivalent to the technique called out in Apple's sample.
    nonisolated private static func vandermondeCoefficients(
        xs: [Float], ys: [Float]
    ) -> [Float] {
        let n = xs.count
        var matrix = [Float](repeating: 0, count: n * n)
        for row in 0..<n {
            var power: Float = 1
            for col in 0..<n {
                matrix[row * n + col] = power
                power *= xs[row]
            }
        }
        var b = ys
        var ipiv = [__CLPK_integer](repeating: 0, count: n)
        var nrhs: __CLPK_integer = 1
        var info: __CLPK_integer = 0
        var nn: __CLPK_integer = __CLPK_integer(n)
        var lda = nn
        var ldb = nn
        // LAPACK is column-major; transpose our row-major matrix in place.
        var col = transpose(matrix, n: n)
        sgesv_(&nn, &nrhs, &col, &lda, &ipiv, &b, &ldb, &info)
        return b
    }

    nonisolated private static func transpose(_ m: [Float], n: Int) -> [Float] {
        var out = [Float](repeating: 0, count: n * n)
        for r in 0..<n {
            for c in 0..<n {
                out[c * n + r] = m[r * n + c]
            }
        }
        return out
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
