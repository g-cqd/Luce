import CoreImage
import Foundation
import Testing

@testable import Luce

@Suite("ShoulderRolloffEffect")
struct ShoulderRolloffEffectTests {
    // MARK: - isActive matrix

    @Test("Inactive when the toggle is off, regardless of intensity")
    func inactiveWhenToggleOff() {
        let effect = ShoulderRolloffEffect()
        let snapshot = EditSnapshot(
            shoulderRolloffEnabled: false,
            shoulderRolloff: 1.0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Inactive when intensity is zero, even if toggle is on")
    func inactiveAtZeroIntensity() {
        let effect = ShoulderRolloffEffect()
        let snapshot = EditSnapshot(
            shoulderRolloffEnabled: true,
            shoulderRolloff: 0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Active when toggle is on and intensity is positive")
    func activeWhenEnabledAndNonZero() {
        let effect = ShoulderRolloffEffect()
        let snapshot = EditSnapshot(
            shoulderRolloffEnabled: true,
            shoulderRolloff: 0.5
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - makeParameters mapping

    @Test("makeParameters forwards snapshot fields with clamping")
    func makeParametersForwardsSnapshotFields() {
        let effect = ShoulderRolloffEffect()
        let snapshot = EditSnapshot(
            shoulderRolloffEnabled: true,
            shoulderRolloff: 0.75,
            shoulderKneePoint: 0.55,
            shoulderStrength: 0.6,
            shoulderWarmth: 0.4
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.intensity == 0.75)
        #expect(params.kneePoint == 0.55)
        #expect(params.shoulderStrength == 0.6)
        #expect(params.warmth == 0.4)
    }

    @Test("makeParameters clamps out-of-range slider values")
    func makeParametersClampsOutOfRange() {
        let effect = ShoulderRolloffEffect()
        let snapshot = EditSnapshot(
            shoulderRolloffEnabled: true,
            shoulderRolloff: 2.0,   // above [0, 1]
            shoulderKneePoint: 0.1,  // below [0.3, 0.8]
            shoulderStrength: -0.3,  // below [0, 1]
            shoulderWarmth: 1.5      // above [0, 1]
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.intensity == 1.0)
        #expect(params.kneePoint == 0.3)
        #expect(params.shoulderStrength == 0.0)
        #expect(params.warmth == 1.0)
    }

    // MARK: - Curve monotonicity

    @Test(
        "Curve anchors are monotonically increasing across the slider range",
        arguments: [
            ShoulderRolloffParams(intensity: 0.0, kneePoint: 0.6, shoulderStrength: 1.0, warmth: 0),
            ShoulderRolloffParams(intensity: 0.5, kneePoint: 0.6, shoulderStrength: 0.5, warmth: 0),
            ShoulderRolloffParams(intensity: 1.0, kneePoint: 0.6, shoulderStrength: 1.0, warmth: 0),
            ShoulderRolloffParams(intensity: 1.0, kneePoint: 0.3, shoulderStrength: 1.0, warmth: 0),
            ShoulderRolloffParams(intensity: 1.0, kneePoint: 0.8, shoulderStrength: 1.0, warmth: 0),
        ]
    )
    func curveIsMonotonic(params: ShoulderRolloffParams) {
        // Both x and y must strictly increase across consecutive anchors,
        // otherwise CIToneCurve's spline produces a non-physical inverse
        // mapping (brighter input → darker output) somewhere on the curve.
        let points = ShoulderRolloffEffect.shoulderCurvePoints(params: params)
        #expect(points.count == 5)
        for i in 1..<points.count {
            #expect(points[i].x > points[i - 1].x)
            #expect(points[i].y >= points[i - 1].y)
        }
    }

    @Test("Curve collapses to identity at zero intensity")
    func curveIsIdentityAtZeroIntensity() {
        let params = ShoulderRolloffParams(
            intensity: 0,
            kneePoint: 0.6,
            shoulderStrength: 1.0,
            warmth: 0
        )
        let points = ShoulderRolloffEffect.shoulderCurvePoints(params: params)
        // Effective strength = strength * intensity = 0, so every (x, y)
        // pair must lie on the identity line within float precision.
        for (x, y) in points {
            #expect(abs(y - x) < 1e-5)
        }
    }

    @Test("Curve below the knee is strictly identity")
    func curveBelowKneeIsIdentity() {
        let params = ShoulderRolloffParams(
            intensity: 1.0,
            kneePoint: 0.6,
            shoulderStrength: 1.0,
            warmth: 0
        )
        let points = ShoulderRolloffEffect.shoulderCurvePoints(params: params)
        // First three anchors (0, knee/2, knee) all live below or at the
        // knee. The shoulder bend only starts at p3, so the first three
        // must be on identity within float precision.
        for i in 0..<3 {
            #expect(abs(points[i].y - points[i].x) < 1e-5)
        }
    }

    @Test("Curve at full strength drops the ceiling below 1.0")
    func curveCompressesCeilingAtFullStrength() {
        let params = ShoulderRolloffParams(
            intensity: 1.0,
            kneePoint: 0.6,
            shoulderStrength: 1.0,
            warmth: 0
        )
        let points = ShoulderRolloffEffect.shoulderCurvePoints(params: params)
        let ceiling = points[4].y
        // At full strength the ceiling should drop by `maxShoulderDrop`.
        let expected = 1 - ShoulderRolloffEffect.maxShoulderDrop
        #expect(abs(ceiling - expected) < 1e-5)
        #expect(ceiling < 1.0)
    }

    // MARK: - Transform short-circuiting

    @Test("transform returns the input image when intensity is zero")
    func transformShortCircuitsAtZeroIntensity() {
        let effect = ShoulderRolloffEffect()
        let input = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let snapshot = EditSnapshot(
            shoulderRolloffEnabled: true,
            shoulderRolloff: 0
        )
        let output = effect.transform(input, snapshot: snapshot, width: 4, height: 4)
        // At zero intensity the guard returns the input verbatim — no
        // CIToneCurve / CIColorMatrix get composed, sparing the pipeline
        // a render pass.
        #expect(output.extent == input.extent)
    }
}
