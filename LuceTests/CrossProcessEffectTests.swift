import CoreImage
import Foundation
import Testing
import simd

@testable import Luce

@Suite("CrossProcessEffect")
struct CrossProcessEffectTests {
    // MARK: - Activation matrix

    @Test("Effect is inactive for an identity snapshot")
    func inactiveAtIdentity() {
        let effect = CrossProcessEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test("Effect is inactive when disabled, even with non-zero intensity")
    func inactiveWhenDisabled() {
        let effect = CrossProcessEffect()
        let snapshot = EditSnapshot(crossProcessEnabled: false, crossProcess: 0.8)
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Effect is inactive when enabled but intensity is zero")
    func inactiveAtZeroIntensity() {
        let effect = CrossProcessEffect()
        let snapshot = EditSnapshot(crossProcessEnabled: true, crossProcess: 0)
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Effect is active when enabled with a positive intensity")
    func activeWhenEnabledWithIntensity() {
        let effect = CrossProcessEffect()
        let snapshot = EditSnapshot(crossProcessEnabled: true, crossProcess: 0.5)
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - Parameter mapping

    @Test("makeParameters mirrors the snapshot field-for-field")
    func parametersMirrorSnapshot() {
        let effect = CrossProcessEffect()
        let snapshot = EditSnapshot(
            crossProcessEnabled: true,
            crossProcess: 0.65,
            crossProcessShadowBias: SIMD3<Float>(-0.04, 0.02, 0.07),
            crossProcessHighlightBias: SIMD3<Float>(0.05, 0.01, -0.03),
            crossProcessSaturationBoost: 1.5,
            crossProcessContrastBoost: 1.25
        )

        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.65)
        #expect(params.shadowBias == SIMD3<Float>(-0.04, 0.02, 0.07))
        #expect(params.highlightBias == SIMD3<Float>(0.05, 0.01, -0.03))
        #expect(params.saturationBoost == 1.5)
        #expect(params.contrastBoost == 1.25)
    }

    @Test("Default snapshot biases match the documented cross-process look")
    func defaultBiasesMatchSpec() {
        let snapshot = EditSnapshot(crossProcessEnabled: true, crossProcess: 1.0)
        let params = CrossProcessEffect().makeParameters(for: snapshot)

        // Defaults the consolidation step is expected to install.
        #expect(params.shadowBias == SIMD3<Float>(-0.05, 0.03, 0.08))
        #expect(params.highlightBias == SIMD3<Float>(0.06, 0.02, -0.04))
        #expect(params.saturationBoost == 1.4)
        #expect(params.contrastBoost == 1.2)
    }

    // MARK: - Curve sanity

    @Test("Curve anchors stay in [0, 1] for all bias values in range")
    func curveAnchorsClampedToUnitRange() {
        // Sweep the full ±0.1 spec range plus a safety margin past it.
        for biasInt in -20...20 {
            let bias = Float(biasInt) / 100  // -0.20 ... +0.20
            let (toe, shoulder) = CrossProcessEffect.curvePoints(
                shadow: bias, highlight: bias
            )
            #expect(toe >= 0 && toe <= 1, "toe out of range for bias \(bias): \(toe)")
            #expect(
                shoulder >= 0 && shoulder <= 1,
                "shoulder out of range for bias \(bias): \(shoulder)"
            )
        }
    }

    @Test("Zero biases produce the identity line (toe=0, shoulder=1)")
    func zeroBiasYieldsIdentity() {
        let (toe, shoulder) = CrossProcessEffect.curvePoints(shadow: 0, highlight: 0)
        #expect(toe == 0)
        #expect(shoulder == 1)
    }

    @Test("Default biases produce a slightly crushed and bleached curve")
    func defaultBiasesShapeTheCurve() {
        // Red channel: shadow -0.05 → toe stays clamped at 0; highlight
        // +0.06 → shoulder clamps at 1.0 (because 1 + 0.06 > 1). The
        // clamp behavior is intentional: it preserves a strictly
        // monotonic line at the cost of compressing the highlight push
        // into the slope. Subsequent CIToneCurve / colorControls stages
        // amplify the difference.
        let (rToe, rShoulder) = CrossProcessEffect.curvePoints(
            shadow: -0.05, highlight: 0.06
        )
        #expect(rToe == 0)
        #expect(rShoulder == 1)

        // Green channel: positive shadow lift, positive highlight lift.
        let (gToe, gShoulder) = CrossProcessEffect.curvePoints(
            shadow: 0.03, highlight: 0.02
        )
        #expect(gToe == 0.03)
        #expect(gShoulder == 1)

        // Blue channel: shadow lift (cyan-green cast) + highlight pull.
        let (bToe, bShoulder) = CrossProcessEffect.curvePoints(
            shadow: 0.08, highlight: -0.04
        )
        #expect(abs(bToe - 0.08) < 1e-6)
        #expect(abs(bShoulder - 0.96) < 1e-6)
    }

    @Test("Polynomial coefficients are well-formed (linear, monotonic non-decreasing)")
    func coefficientsAreLinearAndMonotonic() {
        // The polynomial form is `aX + bX^2 + cX^3 + d` per CIColorPolynomial
        // docs. We pack `[toe, slope, 0, 0]` into CIVector(x:y:z:w:), so the
        // quadratic and cubic terms must always be zero.
        let vector = CrossProcessEffect.coefficients(shadow: -0.05, highlight: 0.06)
        #expect(vector.z == 0)
        #expect(vector.w == 0)

        // Slope (the linear coefficient) must be non-negative — a negative
        // slope would invert the channel and produce a negative image,
        // which is never what the cross-process look wants.
        #expect(vector.y >= 0)
    }

    @Test("Negative shadow bias crushes toe to zero, not below")
    func toeClampsAtZero() {
        let (toe, _) = CrossProcessEffect.curvePoints(shadow: -0.5, highlight: 0)
        #expect(toe == 0)
    }

    @Test("Positive highlight bias clamps shoulder at one, not above")
    func shoulderClampsAtOne() {
        let (_, shoulder) = CrossProcessEffect.curvePoints(shadow: 0, highlight: 0.5)
        #expect(shoulder == 1)
    }

    // MARK: - Transform contract

    @Test("Inactive snapshot transform returns the input unchanged")
    func transformIsIdentityWhenInactive() {
        let effect = CrossProcessEffect()
        let input = CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.1))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let output = effect.transform(input, snapshot: .identity, width: 4, height: 4)
        #expect(output.extent == input.extent)
    }

    @Test("Active snapshot transform preserves the input extent")
    func transformPreservesExtent() {
        let effect = CrossProcessEffect()
        let snapshot = EditSnapshot(crossProcessEnabled: true, crossProcess: 0.7)
        let input = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let output = effect.transform(input, snapshot: snapshot, width: 8, height: 8)
        // CIColorPolynomial preserves extent; sourceOverCompositing
        // unions the foreground and background extents — both are equal
        // here, so the output extent must match the input.
        #expect(output.extent == input.extent)
    }
}
