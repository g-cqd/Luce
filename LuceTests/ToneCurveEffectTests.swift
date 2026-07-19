import CoreImage
import Foundation
import Testing

@testable import Luce

@Suite("ToneCurveEffect")
struct ToneCurveEffectTests {
    @Test("Effect is inactive for an identity snapshot")
    func inactiveAtIdentity() {
        let effect = ToneCurveEffect()
        let snapshot = EditSnapshot.identity
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Effect becomes active once any channel deviates")
    func activeOnMutation() {
        var curve = ToneCurveData.identity
        curve.composite.outputs[2] = 0.6
        let snapshot = EditSnapshot(toneCurve: curve)
        #expect(ToneCurveEffect().isActive(for: snapshot))
    }

    @Test("LUT is monotonic for a monotonic control set")
    func lutMonotonicForMonotonicInputs() {
        // A gentle S-curve: shadows pulled down, highlights lifted —
        // outputs strictly increasing.
        var channel = ToneCurveChannel.identity
        channel.outputs = [0.0, 0.20, 0.50, 0.85, 1.0]
        let lut = ToneCurveEffect.lut(for: channel)
        #expect(lut.count == 256)
        // Verify monotonic non-decreasing (5th-order polynomial fit can
        // wiggle slightly between control points, so we tolerate small
        // numeric drift while requiring overall direction holds).
        var maxDip: Float = 0
        for i in 1..<lut.count {
            maxDip = max(maxDip, lut[i - 1] - lut[i])
        }
        #expect(maxDip < 0.01)
    }

    @Test("LUT is clamped to [0, 1]")
    func lutClampedToUnitRange() {
        // An aggressive curve that would otherwise overshoot via the
        // polynomial fit. The effect's `lut(for:)` clamps each entry.
        var channel = ToneCurveChannel.identity
        channel.outputs = [0.0, 0.4, 0.95, 0.4, 1.0]
        let lut = ToneCurveEffect.lut(for: channel)
        for v in lut {
            #expect(v >= 0 && v <= 1)
        }
    }

    @Test("Identity curve transform returns the input image untouched")
    func transformReturnsInputForIdentitySnapshot() {
        let effect = ToneCurveEffect()
        let input = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let snapshot = EditSnapshot.identity
        let output = effect.transform(input, snapshot: snapshot, width: 4, height: 4)
        // Identity tone curve must short-circuit before any CIToneCurve
        // gets composed — the call site relies on this to skip allocation.
        #expect(output.extent == input.extent)
    }

    /// Regression guard for the per-channel isolation bug: the old code
    /// applied a per-channel curve through `CIToneCurve`, which maps R, G,
    /// and B through the *same* spline — so a red-only curve tinted green
    /// and blue too. The fix routes per-channel curves through
    /// `CIColorCurves`. Rendering baseline vs a red-only lift in the working
    /// colour space (no cross-channel matrix) must move red and leave green
    /// and blue put.
    @Test("A red-only curve changes only the red channel")
    func perChannelCurveTouchesOnlyItsChannel() {
        let effect = ToneCurveEffect()
        let context = CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace
        ])
        // Distinct channels so a leak into green/blue is unambiguous.
        let input = CIImage(color: CIColor(red: 0.3, green: 0.6, blue: 0.9))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))

        let base = Self.sample(
            effect.transform(input, snapshot: .identity, width: 2, height: 2), context: context)

        var curve = ToneCurveData.identity
        curve.red.outputs = [0.0, 0.6, 0.85, 0.95, 1.0]  // strong red lift
        let redLift = Self.sample(
            effect.transform(
                input, snapshot: EditSnapshot(toneCurve: curve), width: 2, height: 2),
            context: context)

        #expect(abs(redLift.r - base.r) > 0.02)  // red moved
        #expect(abs(redLift.g - base.g) < 0.01)  // green untouched
        #expect(abs(redLift.b - base.b) < 0.01)  // blue untouched
    }

    /// Renders a CIImage's top-left pixel to RGBA float in the working
    /// colour space (so channels are read back without a gamut matrix mix).
    private static func sample(
        _ image: CIImage, context: CIContext
    ) -> (r: Float, g: Float, b: Float) {
        var pixel = [Float](repeating: 0, count: 4)
        context.render(
            image,
            toBitmap: &pixel,
            rowBytes: 16,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBAf,
            colorSpace: MetalContext.workingColorSpace
        )
        return (pixel[0], pixel[1], pixel[2])
    }
}
