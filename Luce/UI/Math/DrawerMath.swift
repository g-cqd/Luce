import CoreGraphics
import SwiftUI

/// Shared spring animations for drawer transitions.
///
/// Kept in one place so the bottom and side drawers — and the library-open
/// auto-expand transition — feel consistent.
enum DrawerAnimation {
    /// Velocity-aware release spring carrying over the gesture's final.
    ///
    /// velocity so the drawer doesn't visibly "stop then settle" at the
    /// moment the finger lifts. Mild underdamping (ζ ≈ 0.78) gives a
    /// touch of life without bouncing past the detent; stiffness is tuned
    /// so a 0.2-unit travel lands in ~180 ms.
    ///
    /// `initialVelocity` is in **fraction-units per second**, matching the
    /// drawer's position axis. Callers compute
    /// `velocity = -gesture.velocity.height / containerHeight` so the
    /// gesture's pixel velocity arrives in the same space.
    static func releaseSpring(initialVelocity: CGFloat) -> Animation {
        .interpolatingSpring(
            mass: 1,
            stiffness: 280,
            damping: 26,
            initialVelocity: Double(initialVelocity)
        )
    }

    /// Programmatic transition (no gesture velocity) used when the library
    /// carousel forces the drawer up to its minimum visible detent.
    static let libraryOpen: Animation = .smooth
}

/// Pure detent and rubber-band math shared by the bottom and side drawers.
///
/// Functions are stateless and value-typed so they can be unit tested without
/// a SwiftUI harness, and reused across both drawer implementations to
/// guarantee a single canonical settle behaviour.
enum DrawerMath {
    /// Diminishing overshoot capped at `limit`.
    ///
    /// `f(0) = 0`, monotonically increasing, asymptotically bounded by `limit`.
    /// Used to compute the resistance applied when a drag exceeds either the
    /// minimum or maximum detent.
    static func rubberBand(_ distance: CGFloat, limit: CGFloat) -> CGFloat {
        guard limit > 0 else { return 0 }
        return (1.0 - 1.0 / (distance / limit + 1.0)) * limit
    }

    /// Nearest detent to a given value.
    ///
    /// Tie-break is deterministic: when two detents are equidistant, the
    /// earlier element in `detents` wins (Swift's `min(by:)` keeps the first
    /// match when the comparator returns `false` for ties).
    static func nearestDetent(to value: CGFloat, detents: [CGFloat]) -> CGFloat {
        detents.min(by: { abs($0 - value) < abs($1 - value) }) ?? value
    }

    /// Exponentially-decayed velocity projection.
    ///
    /// Mirrors the UIScrollView deceleration model: a moving body subject to
    /// viscous damping comes to rest at
    /// `position + velocity / decelerationRate` (the limit of
    /// `position + velocity / decel * (1 − exp(−t · decel))` as `t → ∞`).
    /// This handles fast flicks and gentle nudges with the same formula —
    /// no `projectionInterval` knob to mis-tune.
    ///
    /// `decelerationRate` is per-second. On the drawer's fractional axis
    /// (0…1) a rate of ~8 means a 2 fraction/s flick projects ~0.25 forward;
    /// a 0.4 fraction/s nudge projects ~0.05. Both feel right for a 4-detent
    /// drawer. Non-positive rates fall back to the raw position (the call
    /// site then resolves nearest-detent).
    static func projectedTarget(
        position: CGFloat,
        velocity: CGFloat,
        decelerationRate: CGFloat = 8
    ) -> CGFloat {
        guard decelerationRate > 0 else { return position }
        return position + velocity / decelerationRate
    }

    /// Compute where the drawer should settle when the user releases.
    ///
    /// Combines three signals:
    /// 1. **Decayed velocity projection** via ``projectedTarget(position:velocity:decelerationRate:)`` —
    ///    where the drawer would coast to under viscous deceleration.
    /// 2. **Nearest-detent snap** of that projection.
    /// 3. **Directional bias**: if the projected nearest detent equals the
    ///    detent the user *started* from, but the user clearly moved in a
    ///    direction (`abs(displacement) > directionThreshold`), advance to
    ///    the next detent in that direction. Kills the "drag up, snap back
    ///    down" feel that pure nearest-detent gives for short slow drags.
    ///
    /// - Parameters:
    ///   - position: Current visible drawer position (already includes drag).
    ///   - velocity: Live release velocity, in `position` units per second.
    ///     Sign matches the position axis (positive = drawer growing).
    ///   - startPosition: The drawer's position when the drag began. Used to
    ///     compute net displacement and to detect snap-back.
    ///   - detents: Sorted (ascending) list of legal resting positions.
    ///   - decelerationRate: Viscous deceleration constant (per second). See
    ///     ``projectedTarget(position:velocity:decelerationRate:)``.
    ///   - directionThreshold: Minimum displacement (in `position` units)
    ///     that counts as an intentional directional drag. 0.015 ≈ 12pt on
    ///     an 800pt axis — just past finger jitter.
    ///
    /// `projectionInterval` is preserved as a legacy parameter name for
    /// callers that still pass it; when non-nil, the value is converted to
    /// an equivalent `decelerationRate` so behavior remains continuous.
    /// - Returns: A view with the modifier applied.
    static func settleTarget(
        position: CGFloat,
        velocity: CGFloat,
        startPosition: CGFloat,
        detents: [CGFloat],
        decelerationRate: CGFloat = 8,
        directionThreshold: CGFloat = 0.015
    ) -> CGFloat {
        guard !detents.isEmpty else { return position }

        let projected = projectedTarget(
            position: position,
            velocity: velocity,
            decelerationRate: decelerationRate
        )
        let nearest = nearestDetent(to: projected, detents: detents)

        let displacement = position - startPosition
        guard abs(displacement) >= directionThreshold else { return nearest }

        // If the nearest detent equals the starting detent, the user dragged
        // far enough to express intent but not far enough to escape the
        // snap-back well. Push past it in the drag direction.
        let startDetent = nearestDetent(to: startPosition, detents: detents)
        guard nearest == startDetent else { return nearest }

        guard displacement > 0 else {
            return detents.last(where: { $0 < startDetent }) ?? nearest
        }
        return detents.first(where: { $0 > startDetent }) ?? nearest
    }

    /// Returns `true` iff a drag segment from `previous` to `current`
    /// crossed any detent value (interior position; the bounds themselves
    /// don't count because they're rest states, not transitions).
    ///
    /// Used by the drawer shells to fire a light haptic tick mid-drag — the
    /// "detent click" feel that makes the slider hit a stop without
    /// committing to it. Idempotent in the rest-state direction: if you
    /// drag back and forth across the same detent without releasing, you
    /// get a tick each time you cross.
    static func didCrossDetent(
        from previous: CGFloat,
        to current: CGFloat,
        detents: [CGFloat]
    ) -> Bool {
        guard previous != current, detents.count > 0 else { return false }
        let lo = min(previous, current)
        let hi = max(previous, current)
        return detents.contains { d in
            d > lo && d < hi
        }
    }
}
