import Testing

@testable import Luce

/// Pure-math unit tests for `ValueSlider`.
///
/// The view itself is a thin binding-driven row; the value-transformation
/// logic — snap-to-step and baseline-crossing detection — is extracted into
/// static methods so it can be exercised without SwiftUI.
@Suite("ValueSlider math")
struct ValueSliderTests {

    // MARK: - snapped(_:step:)

    @Test func snappedWithoutStepIsIdentity() {
        #expect(ValueSlider<Double>.snapped(0.37, step: nil) == 0.37)
        #expect(ValueSlider<Double>.snapped(-2.5, step: nil) == -2.5)
    }

    @Test func snappedWithZeroStepIsIdentity() {
        #expect(ValueSlider<Double>.snapped(0.37, step: 0) == 0.37)
    }

    @Test func snappedWithNegativeStepIsIdentity() {
        #expect(ValueSlider<Double>.snapped(0.37, step: -0.1) == 0.37)
    }

    @Test func snappedRoundsToNearestMultiple() {
        // Step 0.25 is a negative-power-of-two fraction, so `n * step` is
        // exactly representable in IEEE 754 — the test can assert exact
        // equality without float drift.
        #expect(ValueSlider<Double>.snapped(0.10, step: 0.25) == 0.00)
        #expect(ValueSlider<Double>.snapped(0.13, step: 0.25) == 0.25)
        #expect(ValueSlider<Double>.snapped(0.24, step: 0.25) == 0.25)
        #expect(ValueSlider<Double>.snapped(0.38, step: 0.25) == 0.50)
        #expect(ValueSlider<Double>.snapped(0.74, step: 0.25) == 0.75)
    }

    @Test func snappedHandlesCoarseStep() {
        // 5525 / 50 = 110.5 is representable exactly; schoolbook rounding
        // rounds the half *away from zero*, so 110.5 → 111 → 5550.
        #expect(ValueSlider<Double>.snapped(5524, step: 50) == 5500)
        #expect(ValueSlider<Double>.snapped(5525, step: 50) == 5550)
        #expect(ValueSlider<Double>.snapped(5526, step: 50) == 5550)
    }

    @Test func snappedHandlesNegativeValues() {
        #expect(ValueSlider<Double>.snapped(-0.16, step: 0.1) == -0.2)
        #expect(ValueSlider<Double>.snapped(-0.12, step: 0.1) == -0.1)
    }

    // MARK: - crossedBaseline(from:to:baseline:)

    @Test func crossedBaselineDetectsAscendingCross() {
        #expect(ValueSlider<Double>.crossedBaseline(from: -0.1, to: 0.05, baseline: 0))
    }

    @Test func crossedBaselineDetectsDescendingCross() {
        #expect(ValueSlider<Double>.crossedBaseline(from: 0.1, to: -0.05, baseline: 0))
    }

    @Test func crossedBaselineDetectsExactArrivalFromBelow() {
        #expect(ValueSlider<Double>.crossedBaseline(from: -0.01, to: 0, baseline: 0))
    }

    @Test func crossedBaselineDetectsExactArrivalFromAbove() {
        #expect(ValueSlider<Double>.crossedBaseline(from: 0.01, to: 0, baseline: 0))
    }

    @Test func crossedBaselineIgnoresSameSideMovement() {
        #expect(!ValueSlider<Double>.crossedBaseline(from: 0.1, to: 0.2, baseline: 0))
        #expect(!ValueSlider<Double>.crossedBaseline(from: -0.2, to: -0.1, baseline: 0))
    }

    @Test func crossedBaselineIgnoresStaticValue() {
        #expect(!ValueSlider<Double>.crossedBaseline(from: 0.5, to: 0.5, baseline: 0))
    }

    @Test func crossedBaselineSupportsNonZeroBaseline() {
        // Simulates a Kelvin slider with baseline 5500
        #expect(ValueSlider<Double>.crossedBaseline(from: 5499, to: 5501, baseline: 5500))
        #expect(ValueSlider<Double>.crossedBaseline(from: 5501, to: 5499, baseline: 5500))
        #expect(!ValueSlider<Double>.crossedBaseline(from: 5600, to: 5700, baseline: 5500))
    }
}
