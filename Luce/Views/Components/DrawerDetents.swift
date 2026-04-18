import CoreGraphics
import SwiftUI

/// Shared spring animations for drawer transitions.
///
/// Kept in one place so the bottom and side drawers — and the library-open
/// auto-expand transition — feel consistent. Earlier the bottom drawer used
/// `.spring(0.32, 0.84)` while the side drawer and library-open used
/// `.spring(0.34, 0.86)`, making perceived snappiness inconsistent.
enum DrawerAnimation {
    /// Spring applied when a drag gesture releases. Slightly quicker than
    /// the library-open spring so the drawer feels responsive to finger
    /// input, without overshooting enough to require rubber-banding.
    static let dragRelease: Animation = .smooth

    /// Spring applied when the library carousel forces the drawer up to its
    /// minimum visible detent. Shares response/damping with `dragRelease`
    /// so consecutive transitions feel uniform.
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

    /// Compute where the drawer should settle when the user releases.
    ///
    /// Combines three signals:
    /// 1. **Velocity projection.** Where the drag would land if it kept going
    ///    at its current velocity for `projectionInterval` seconds. This is the
    ///    primary signal for flicks.
    /// 2. **Nearest-detent snap.** The detent closest to the projected position.
    ///    This is what most low-velocity releases resolve to.
    /// 3. **Directional bias.** If the projected nearest detent equals the
    ///    detent the user *started* from, but the user clearly moved in a
    ///    direction (`abs(displacement) > directionThreshold`), advance to the
    ///    next detent in that direction. This kills the "drag up, snap back
    ///    down" feel that pure nearest-detent produces for short slow drags.
    ///
    /// Parameters:
    /// - `position`: Current visible drawer position (already includes drag).
    /// - `velocity`: Live release velocity, in the same units as `position`,
    ///   per second. Sign matches the position axis (positive = "drawer
    ///   growing" direction).
    /// - `startPosition`: The drawer's position when the drag began. Used to
    ///   compute net displacement and to detect snap-back.
    /// - `detents`: Sorted (ascending) list of legal resting positions.
    /// - `projectionInterval`: Time horizon for the velocity projection. 0.18
    ///   matches the perceived feel of UIScrollView's deceleration on a 100pt
    ///   range without overshooting many detents.
    /// - `directionThreshold`: Minimum displacement (in `position` units) that
    ///   counts as an intentional directional drag. 0.015 ≈ 12pt on an 800pt
    ///   axis, just past finger-jitter.
    static func settleTarget(
        position: CGFloat,
        velocity: CGFloat,
        startPosition: CGFloat,
        detents: [CGFloat],
        projectionInterval: CGFloat = 0.18,
        directionThreshold: CGFloat = 0.015
    ) -> CGFloat {
        guard !detents.isEmpty else { return position }

        let projected = position + velocity * projectionInterval
        let nearest = nearestDetent(to: projected, detents: detents)

        let displacement = position - startPosition
        guard abs(displacement) >= directionThreshold else { return nearest }

        // If the nearest detent equals the starting detent, the user dragged
        // far enough to express intent but not far enough to escape the
        // snap-back well. Push past it in the drag direction.
        let startDetent = nearestDetent(to: startPosition, detents: detents)
        guard nearest == startDetent else { return nearest }

        if displacement > 0 {
            return detents.first(where: { $0 > startDetent }) ?? nearest
        } else {
            return detents.last(where: { $0 < startDetent }) ?? nearest
        }
    }
}
