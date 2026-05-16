import CoreGraphics
import Testing

@testable import Luce

@Suite("DrawerMath Tests")
struct DrawerMathTests {

    // MARK: - rubberBand

    @Test func rubberBandIsZeroAtZero() {
        #expect(DrawerMath.rubberBand(0, limit: 0.04) == 0)
    }

    @Test func rubberBandIsMonotonic() {
        let limit: CGFloat = 0.04
        var previous: CGFloat = -1
        for d in stride(from: CGFloat(0), through: CGFloat(0.5), by: 0.01) {
            let value = DrawerMath.rubberBand(d, limit: limit)
            #expect(value > previous)
            previous = value
        }
    }

    @Test func rubberBandAsymptoticallyBoundedByLimit() {
        let limit: CGFloat = 0.04
        // At very large distances the result must approach but never exceed `limit`.
        let largeDistance: CGFloat = 100
        let value = DrawerMath.rubberBand(largeDistance, limit: limit)
        #expect(value < limit)
        #expect(value > limit * 0.99)
    }

    @Test func rubberBandHandlesZeroOrNegativeLimit() {
        #expect(DrawerMath.rubberBand(10, limit: 0) == 0)
        #expect(DrawerMath.rubberBand(10, limit: -0.04) == 0)
    }

    // MARK: - nearestDetent

    @Test func nearestDetentReturnsExactMatch() {
        let detents: [CGFloat] = [0.12, 0.28, 0.50, 0.68]
        #expect(DrawerMath.nearestDetent(to: 0.28, detents: detents) == 0.28)
    }

    @Test func nearestDetentChoosesClosestValue() {
        let detents: [CGFloat] = [0.12, 0.28, 0.50, 0.68]
        #expect(DrawerMath.nearestDetent(to: 0.40, detents: detents) == 0.50)
        #expect(DrawerMath.nearestDetent(to: 0.20, detents: detents) == 0.12)
        #expect(DrawerMath.nearestDetent(to: 0.21, detents: detents) == 0.28)
    }

    @Test func nearestDetentTieBreakIsDeterministic() {
        // Equidistant between 0.10 and 0.20: midpoint is 0.15.
        // `min(by:)` returns the FIRST element when the comparator
        // returns `false` for ties — so 0.10 wins deterministically.
        let detents: [CGFloat] = [0.10, 0.20]
        #expect(DrawerMath.nearestDetent(to: 0.15, detents: detents) == 0.10)
    }

    @Test func nearestDetentReturnsValueForEmptyDetents() {
        #expect(DrawerMath.nearestDetent(to: 0.5, detents: []) == 0.5)
    }

    // MARK: - settleTarget

    private static let detents: [CGFloat] = [0.12, 0.28, 0.50, 0.68]

    @Test func settleTargetSnapsToProjectedNearestForFlick() {
        // Released at 0.30 with a strong upward velocity → projects to ~0.48 → 0.50
        let target = DrawerMath.settleTarget(
            position: 0.30,
            velocity: 1.0,  // 1.0 fraction/sec upward
            startPosition: 0.28,
            detents: Self.detents
        )
        #expect(target == 0.50)
    }

    @Test func settleTargetWithNoVelocityUsesNearestToCurrentPosition() {
        // Released at 0.45 with no velocity → 0.50 (nearest)
        let target = DrawerMath.settleTarget(
            position: 0.45,
            velocity: 0,
            startPosition: 0.28,
            detents: Self.detents
        )
        #expect(target == 0.50)
    }

    @Test func settleTargetAppliesDirectionalBiasForShortIntentionalDrag() {
        // Released at 0.31 with no velocity. Nearest is 0.28 (start), but
        // displacement (+0.03 > 0.015 threshold) shows clear upward intent
        // → snap up to next detent (0.50).
        let target = DrawerMath.settleTarget(
            position: 0.31,
            velocity: 0,
            startPosition: 0.28,
            detents: Self.detents
        )
        #expect(target == 0.50)
    }

    @Test func settleTargetDirectionalBiasGoesDownWhenDraggedDown() {
        // Released at 0.25 with no velocity. Nearest is 0.28 (start), but
        // displacement (-0.03) shows clear downward intent → snap to 0.12.
        let target = DrawerMath.settleTarget(
            position: 0.25,
            velocity: 0,
            startPosition: 0.28,
            detents: Self.detents
        )
        #expect(target == 0.12)
    }

    @Test func settleTargetDoesNotApplyBiasForFingerJitter() {
        // Tiny displacement (+0.005) below threshold → just nearest detent.
        let target = DrawerMath.settleTarget(
            position: 0.285,
            velocity: 0,
            startPosition: 0.28,
            detents: Self.detents
        )
        #expect(target == 0.28)
    }

    @Test func settleTargetCannotEscapeBoundsViaDirectionalBias() {
        // At max detent, dragging up shouldn't try to find a non-existent
        // higher detent — fall back to the nearest.
        let target = DrawerMath.settleTarget(
            position: 0.70,
            velocity: 0,
            startPosition: 0.68,
            detents: Self.detents
        )
        #expect(target == 0.68)
    }

    // MARK: - projectedTarget (decayed velocity)

    @Test func projectedTargetWithZeroVelocityReturnsPosition() {
        let p = DrawerMath.projectedTarget(position: 0.42, velocity: 0)
        #expect(p == 0.42)
    }

    @Test func projectedTargetExtendsInVelocityDirection() {
        let forward = DrawerMath.projectedTarget(
            position: 0.30, velocity: 1.6, decelerationRate: 8
        )
        #expect(forward > 0.30)

        let backward = DrawerMath.projectedTarget(
            position: 0.30, velocity: -1.6, decelerationRate: 8
        )
        #expect(backward < 0.30)
    }

    @Test func projectedTargetUsesDecayedVelocity() {
        // p + v / decel : 0.30 + 1.6 / 8 = 0.50
        let p = DrawerMath.projectedTarget(
            position: 0.30, velocity: 1.6, decelerationRate: 8
        )
        #expect(abs(p - 0.50) < 1e-9)
    }

    @Test func projectedTargetNonPositiveDecelerationFallsBackToPosition() {
        let zero = DrawerMath.projectedTarget(
            position: 0.30, velocity: 1.0, decelerationRate: 0
        )
        #expect(zero == 0.30)

        let negative = DrawerMath.projectedTarget(
            position: 0.30, velocity: 1.0, decelerationRate: -1
        )
        #expect(negative == 0.30)
    }

    // MARK: - didCrossDetent

    @Test func didCrossDetentFiresOnInteriorCrossing() {
        #expect(DrawerMath.didCrossDetent(from: 0.25, to: 0.30, detents: Self.detents))
        #expect(DrawerMath.didCrossDetent(from: 0.30, to: 0.25, detents: Self.detents))
    }

    @Test func didCrossDetentIsFalseWhenSegmentDoesNotSpanDetent() {
        #expect(!DrawerMath.didCrossDetent(from: 0.29, to: 0.30, detents: Self.detents))
        #expect(!DrawerMath.didCrossDetent(from: 0.30, to: 0.31, detents: Self.detents))
    }

    @Test func didCrossDetentExcludesEndpoints() {
        // Endpoints are rest states, not transitions — landing exactly on a
        // detent shouldn't repeatedly fire a tick.
        #expect(!DrawerMath.didCrossDetent(from: 0.28, to: 0.28, detents: Self.detents))
        #expect(!DrawerMath.didCrossDetent(from: 0.28, to: 0.30, detents: Self.detents))
        #expect(!DrawerMath.didCrossDetent(from: 0.26, to: 0.28, detents: Self.detents))
    }

    @Test func didCrossDetentHandlesEmptyDetents() {
        #expect(!DrawerMath.didCrossDetent(from: 0.1, to: 0.9, detents: []))
    }
}
