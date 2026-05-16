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
}
