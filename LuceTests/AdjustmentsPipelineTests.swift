import CoreGraphics
import CoreImage
import Foundation
import Testing

@testable import Luce

/// Numerical tests for the pipeline math changes in `AdjustmentsEffect` and.
///
/// `TemperatureEffect`. These render 1×1 synthetic CIImages through the pure
/// `transform(_:snapshot:width:height:)` entry points and read back floating-
/// point pixel values via a linear-sRGB `CIContext`, so curve-shape assertions
/// aren't confused by sRGB OETF.
@Suite("Adjustments & Temperature Pipeline Math")
struct AdjustmentsPipelineTests {
    // MARK: - Shared render helpers

    /// Linear sRGB color space — used for both input synthesis and readback so
    /// CIToneCurve's control-point math can be reasoned about in the same space
    /// the test inputs are specified in.
    private static let linearColorSpace: CGColorSpace = {
        CGColorSpace(name: CGColorSpace.linearSRGB) ?? CGColorSpaceCreateDeviceRGB()
    }()

    /// Shared CIContext configured to skip the sRGB OETF on output.
    private static let context: CIContext = {
        let options: [CIContextOption: Any] = [
            .workingColorSpace: linearColorSpace,
            .outputColorSpace: linearColorSpace,
        ]
        return CIContext(options: options)
    }()

    /// Builds a 1×1 CIImage filled with the given linear-light RGB triple.
    private static func solid(
        r: CGFloat,
        g: CGFloat,
        b: CGFloat
    ) -> CIImage {
        let color =
            CIColor(red: r, green: g, blue: b, colorSpace: linearColorSpace)
            ?? CIColor(red: r, green: g, blue: b)
        return CIImage(color: color)
            .cropped(to: CGRect(origin: .zero, size: CGSize(width: 1, height: 1)))
    }

    /// Renders the first pixel of `image` into linear-light RGBA float channels.
    private static func readLinearPixel(_ image: CIImage) -> (
        r: Float, g: Float, b: Float, a: Float
    ) {
        var pixel: [Float] = [0, 0, 0, 0]
        let bounds = CGRect(origin: .zero, size: CGSize(width: 1, height: 1))
        pixel.withUnsafeMutableBytes { buf in
            guard let base = buf.baseAddress else { return }
            context.render(
                image,
                toBitmap: base,
                rowBytes: 16,
                bounds: bounds,
                format: .RGBAf,
                colorSpace: linearColorSpace
            )
        }
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }

    // MARK: - Brightness / Contrast

    @Test func brightnessAtMaxIsPerceptuallyBounded() {
        let effect = AdjustmentsEffect()
        let snapshot = EditSnapshot(brightness: 1.0)
        let input = Self.solid(r: 0.5, g: 0.5, b: 0.5)

        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        let (r, _, _, _) = Self.readLinearPixel(output)

        // With brightnessGain = 0.15, CIColorControls.brightness is +0.15, so
        // mid-gray should rise to ~0.65 in linear light — comfortably below any
        // blowout threshold.
        #expect(r > 0.5, "brightness +1 should lift mid-gray above 0.5 (got \(r))")
        #expect(r < 0.80, "brightness +1 must not blow mid-gray past 0.80 (got \(r))")
    }

    @Test func contrastAtMaxExpandsRangeModerately() {
        let effect = AdjustmentsEffect()
        let snapshot = EditSnapshot(contrast: 1.0)

        let blackOut = effect.transform(
            Self.solid(r: 0, g: 0, b: 0),
            snapshot: snapshot,
            width: 1,
            height: 1
        )
        let whiteOut = effect.transform(
            Self.solid(r: 1, g: 1, b: 1),
            snapshot: snapshot,
            width: 1,
            height: 1
        )
        let midOut = effect.transform(
            Self.solid(r: 0.5, g: 0.5, b: 0.5),
            snapshot: snapshot,
            width: 1,
            height: 1
        )

        let blackR = Self.readLinearPixel(blackOut).r
        let whiteR = Self.readLinearPixel(whiteOut).r
        let midR = Self.readLinearPixel(midOut).r

        // CIColorControls.contrast does pivot-around-0.5 expansion without
        // clamping, so at contrast=+1 (multiplier 1.35) the endpoints leave
        // the [0, 1] range. `.RGBAf` readback preserves those unclamped
        // floats. The contract we care about: midpoint stays at 0.5, blacks
        // go below original, whites go above original — i.e., the dynamic
        // range expanded symmetrically.
        #expect(blackR < 0.0, "black should expand below 0 at contrast=+1 (got \(blackR))")
        #expect(whiteR > 1.0, "white should expand above 1 at contrast=+1 (got \(whiteR))")
        #expect(
            abs(blackR + (whiteR - 1)) < 0.05,
            "expansion should be symmetric around 0.5 (blackR=\(blackR), whiteR=\(whiteR))"
        )
        #expect(abs(midR - 0.5) < 0.05, "midpoint should stay near 0.5 (got \(midR))")
    }

    // MARK: - Whites / Blacks input-endpoint anchoring

    @Test func whitesPositivePullsWhiteInput() {
        let effect = AdjustmentsEffect()
        let snapshot = EditSnapshot(whites: 1.0)

        // At whites=+1 the tone curve's point4.x shifts to 1 - 0.20 = 0.80, so
        // a linear input of 0.80 should reach (or practically reach) output 1.0.
        let input = Self.solid(r: 0.80, g: 0.80, b: 0.80)
        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        let r = Self.readLinearPixel(output).r

        #expect(
            abs(r - 1.0) < 0.05,
            "input x=0.80 with whites=+1 should map near 1.0 (got \(r))"
        )
    }

    @Test func blacksNegativeDeepensShadows() {
        let effect = AdjustmentsEffect()
        let snapshot = EditSnapshot(blacks: -1.0)

        // At blacks=-1 the curve moves the black input endpoint right and pulls
        // the quarter-tone anchor down. We probe at x=0.25 to verify the
        // quarter-tone region is darker than identity without hard-coding the
        // exact spline interpolation Core Image chooses between the control
        // points.
        let input = Self.solid(r: 0.25, g: 0.25, b: 0.25)
        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        let r = Self.readLinearPixel(output).r

        // Identity comparison — same input with blacks=0 stays at 0.25.
        let identityOutput = effect.transform(
            input,
            snapshot: .identity,
            width: 1,
            height: 1
        )
        let identityR = Self.readLinearPixel(identityOutput).r

        #expect(
            r < identityR, "blacks=-1 must output darker than identity (got \(r) vs \(identityR))")
        #expect(
            identityR - r > 0.005,
            "blacks=-1 should produce a visible darkening in the quarter tones (identity=\(identityR), got \(r))"
        )
        #expect(r >= 0.0, "output must not go negative (got \(r))")
    }

    // MARK: - Temperature parity (warm shift)

    @Test func temperatureWarmShiftMovesRedPositiveAt5500() {
        let effect = TemperatureEffect()
        let snapshot = EditSnapshot(
            sourceTemperature: 5500,
            temperature: 7000
        )
        // Neutral linear-gray patch as the working reference.
        let input = Self.solid(r: 0.5, g: 0.5, b: 0.5)
        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        let pixel = Self.readLinearPixel(output)

        #expect(
            pixel.r > pixel.g,
            "warm target (7000K from 5500K) should shift red above green (R=\(pixel.r), G=\(pixel.g))"
        )
        #expect(
            pixel.r > pixel.b,
            "warm target should shift red above blue (R=\(pixel.r), B=\(pixel.b))"
        )
    }

    @Test func temperatureWarmShiftMovesRedPositiveAt7500() {
        let effect = TemperatureEffect()
        let snapshot = EditSnapshot(
            sourceTemperature: 7500,
            temperature: 8500
        )
        let input = Self.solid(r: 0.5, g: 0.5, b: 0.5)
        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        let pixel = Self.readLinearPixel(output)

        // Same direction (warmer target than source → red rises) regardless of
        // the source illuminant, because `neutral` = source and `targetNeutral`
        // = target follow CIRAWFilter.neutralTemperature semantics.
        #expect(
            pixel.r > pixel.g,
            "warm target from 7500K should still shift red above green (R=\(pixel.r), G=\(pixel.g))"
        )
    }
}
