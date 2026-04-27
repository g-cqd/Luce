import Testing

@testable import Luce

@Suite("SnapStrategy")
struct SnapStrategyTests {

    // MARK: - .none

    @Test func noneReturnsValueClampedToRange() {
        let s: SnapStrategy<Double> = .none
        #expect(s.snapped(0.5, in: 0...1) == 0.5)
        #expect(s.snapped(-1, in: 0...1) == 0)
        #expect(s.snapped(2, in: 0...1) == 1)
    }

    @Test func noneYieldsNoTargets() {
        let s: SnapStrategy<Double> = .none
        #expect(s.snapTargets(in: 0...1).isEmpty)
    }

    // MARK: - .frequency

    @Test func frequencySnapsToNearestMultiple() {
        let s: SnapStrategy<Double> = .frequency(step: 0.1)
        #expect(s.snapped(0.43, in: 0...1) == 0.4)
        #expect(s.snapped(0.46, in: 0...1) == 0.5)
        #expect(s.snapped(0.5, in: 0...1) == 0.5)
    }

    @Test func frequencyHonoursAnchor() {
        // Anchor at 0, step 0.1, so targets are …, -0.1, 0, 0.1, …
        let zeroAnchored: SnapStrategy<Double> = .frequency(step: 0.1, anchor: 0)
        #expect(zeroAnchored.snapped(-0.04, in: -1...1) == 0)
        #expect(zeroAnchored.snapped(-0.06, in: -1...1) == -0.1)

        // Anchor at the lower bound (native `Slider(step:)` semantics).
        let lbAnchored: SnapStrategy<Double> = .frequency(step: 5, anchor: 0)
        #expect(lbAnchored.snapped(7, in: 0...100) == 5)
        #expect(lbAnchored.snapped(8, in: 0...100) == 10)
    }

    @Test func frequencyClampsResultToRange() {
        // A value above the top bound that rounds to a higher multiple
        // must be clamped down to the upper bound.
        let s: SnapStrategy<Double> = .frequency(step: 0.3, anchor: 0)
        // 1.0 / 0.3 ≈ 3.33 → rounds to 3 → 0.9 ≤ 1.0, good.
        #expect(s.snapped(1.0, in: 0...1) == 0.9)

        // Stepping 0.4 over 0...1 has targets {0, 0.4, 0.8} and 1.2 (out).
        // A query of 1.05 (out of range) must return the upper bound.
        let s2: SnapStrategy<Double> = .frequency(step: 0.4, anchor: 0)
        #expect(s2.snapped(1.05, in: 0...1) == 1.0)
    }

    @Test func frequencyNonPositiveStepBehavesLikeNone() {
        let zero: SnapStrategy<Double> = .frequency(step: 0)
        #expect(zero.snapped(0.43, in: 0...1) == 0.43)
        #expect(zero.snapTargets(in: 0...1).isEmpty)

        let negative: SnapStrategy<Double> = .frequency(step: -0.1)
        #expect(negative.snapped(0.43, in: 0...1) == 0.43)
        #expect(negative.snapTargets(in: 0...1).isEmpty)
    }

    @Test func frequencyTargetsCoverRange() {
        let s: SnapStrategy<Double> = .frequency(step: 0.25)
        let targets = s.snapTargets(in: 0...1)
        #expect(targets == [0, 0.25, 0.5, 0.75, 1.0])
    }

    @Test func frequencyTargetsRespectAnchor() {
        // Targets at … -1, -0.5, 0, 0.5, 1 …
        let s: SnapStrategy<Double> = .frequency(step: 0.5, anchor: 0)
        let targets = s.snapTargets(in: -1...1)
        #expect(targets == [-1, -0.5, 0, 0.5, 1])
    }

    // MARK: - .fixed

    @Test func fixedSnapsToNearestPosition() {
        let s: SnapStrategy<Double> = .fixed(positions: [0, 0.25, 0.5, 0.75, 1.0])
        #expect(s.snapped(0.30, in: 0...1) == 0.25)
        #expect(s.snapped(0.40, in: 0...1) == 0.5)
        #expect(s.snapped(0.0, in: 0...1) == 0.0)
        #expect(s.snapped(1.0, in: 0...1) == 1.0)
    }

    @Test func fixedFiltersOutOfRangePositions() {
        // A global preset list reused across narrower ranges.
        let s: SnapStrategy<Double> = .fixed(positions: [-1, 0, 0.5, 1, 2])
        #expect(s.snapped(0.4, in: 0...1) == 0.5)
        // 2 is out of range; 0.95 should snap to 1, not 2.
        #expect(s.snapped(0.95, in: 0...1) == 1)
    }

    @Test func fixedReturnsClampedValueWhenAllOutOfRange() {
        let s: SnapStrategy<Double> = .fixed(positions: [-2, -1, 5])
        #expect(s.snapped(0.4, in: 0...1) == 0.4)
        #expect(s.snapped(-1, in: 0...1) == 0)
    }

    @Test func fixedTargetsAreSortedAndFiltered() {
        let s: SnapStrategy<Double> = .fixed(positions: [1, -2, 0.5, 0, 5])
        let targets = s.snapTargets(in: 0...1)
        #expect(targets == [0, 0.5, 1])
    }

    // MARK: - magneticallySnapped

    @Test func magneticOnlySnapsWithinTolerance() {
        let s: SnapStrategy<Double> = .frequency(step: 0.1)
        // Outside the tolerance band: pass through.
        #expect(s.magneticallySnapped(0.43, in: 0...1, tolerance: 0.005) == 0.43)
        // Inside the tolerance band: snap.
        let result = s.magneticallySnapped(0.401, in: 0...1, tolerance: 0.005)
        #expect(abs(result - 0.4) < 1e-9)
    }

    @Test func magneticToleranceClampsResultToRange() {
        let s: SnapStrategy<Double> = .frequency(step: 0.1)
        let result = s.magneticallySnapped(2.0, in: 0...1, tolerance: 0.05)
        #expect(result == 1.0)
    }

    @Test func magneticNegativeToleranceFallsBackToPassthrough() {
        let s: SnapStrategy<Double> = .frequency(step: 0.1)
        // Negative tolerance is invalid; the value should pass through
        // (still clamped to range).
        #expect(s.magneticallySnapped(0.43, in: 0...1, tolerance: -1) == 0.43)
        #expect(s.magneticallySnapped(2.0, in: 0...1, tolerance: -1) == 1.0)
    }

    // MARK: - Generic / axis-agnostic reuse

    @Test func worksOverAFloatScalar() {
        let s: SnapStrategy<Float> = .frequency(step: 0.1)
        #expect(s.snapped(0.43, in: 0...1) == 0.4)
    }

    @Test func equatabilityHoldsOnEnumCases() {
        let a: SnapStrategy<Double> = .frequency(step: 0.1, anchor: 0)
        let b: SnapStrategy<Double> = .frequency(step: 0.1, anchor: 0)
        let c: SnapStrategy<Double> = .frequency(step: 0.2, anchor: 0)
        #expect(a == b)
        #expect(a != c)
        #expect(SnapStrategy<Double>.none == SnapStrategy<Double>.none)
    }

    // MARK: - Empty / degenerate ranges

    @Test func emptyRangeYieldsNoTargets() {
        let s: SnapStrategy<Double> = .frequency(step: 0.1)
        // An inverted range — math should not crash and should not
        // synthesise targets.
        let inverted = ClosedRange(uncheckedBounds: (lower: 1.0, upper: 0.0))
        #expect(s.snapTargets(in: inverted).isEmpty)
    }
}
