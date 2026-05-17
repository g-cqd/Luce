import Foundation

/// Strategy for snapping a continuous value onto a discrete set of targets.
///
/// Pure value type. Generic over `BinaryFloatingPoint`, so it composes with
/// `Float`, `Double`, `CGFloat`, or any custom floating-point scalar a
/// caller might use. **Axis-agnostic** — the strategy operates on a single
/// scalar, so a horizontal drag's `x`, a vertical drag's `y`, a rotation's
/// angle, or any other 1-D axis can all funnel through the same math.
///
/// Three flavours of snap target:
/// - ``none`` — pass-through, no snapping (still clamped to range when
///   the caller invokes ``snapped(_:in:)``).
/// - ``frequency(step:anchor:)`` — every multiple of `step` away from
///   `anchor` (the classic "step value" of native `Slider`).
/// - ``fixed(positions:)`` — an arbitrary, possibly unevenly-spaced list
///   of targets (e.g. preset stops on a quality slider: 0.25, 0.5, 0.7,
///   0.9, 1.0).
///
/// # Example
///
/// ```swift
/// let snap: SnapStrategy<Double> = .frequency(step: 0.1)
/// snap.snapped(0.43, in: 0...1)               // 0.4
///
/// let presets: SnapStrategy<Double> = .fixed(positions: [0, 0.25, 0.5, 1])
/// presets.snapped(0.4, in: 0...1)             // 0.5
///
/// // Magnetic feel: only snap when within tolerance of a target.
/// snap.magneticallySnapped(0.43, in: 0...1, tolerance: 0.005)  // 0.43
/// snap.magneticallySnapped(0.401, in: 0...1, tolerance: 0.005) // 0.4
///
/// // Tick rendering: ask for all targets inside the range.
/// snap.snapTargets(in: 0...1)                 // [0, 0.1, 0.2, …, 1.0]
/// ```
///
/// # Reuse
///
/// `CustomSlider` is the canonical consumer, but the strategy is
/// deliberately decoupled from any view type. A future rotary control,
/// scrubber, or numeric stepper can take a `SnapStrategy<Double>` and
/// reuse the math without taking a dependency on the slider primitive.
enum SnapStrategy<Value: BinaryFloatingPoint>: Sendable, Equatable
where Value: Sendable {
    /// No snapping — values pass through unchanged. ``snapped(_:in:)``
    /// still clamps the result to the supplied range, matching the
    /// behaviour of the snapping cases.
    case none

    /// Snap to multiples of `step` offset by `anchor`.
    ///
    /// Equivalent to native `Slider`'s `step:` parameter when `anchor`
    /// equals the lower bound. The default `anchor` of `0` is convenient
    /// for symmetric ranges around zero (e.g. `-1...1` with `step: 0.1`
    /// gives targets `-1, -0.9, …, 0.9, 1.0`).
    ///
    /// A non-positive `step` is treated as ``none``.
    case frequency(step: Value, anchor: Value = 0)

    /// Snap to the nearest of an explicit list of values.
    ///
    /// Positions outside the consumer-supplied range are filtered out at
    /// snap time, so callers can pass a global preset list once and
    /// reuse it across sliders with different bounds. An empty list is
    /// treated as ``none``.
    case fixed(positions: [Value])

    // MARK: - Snapping

    /// Snap `value` to the nearest snap target on this strategy.
    ///
    /// The
    /// result is always inside `range`. When the strategy is ``none``
    /// or has no usable targets, returns `value` clamped to `range`.
    func snapped(_ value: Value, in range: ClosedRange<Value>) -> Value {
        let clamped = SnapStrategy.clamp(value, to: range)
        guard let target = nearestTarget(to: clamped, in: range) else {
            return clamped
        }
        return target
    }

    /// Like ``snapped(_:in:)`` but only snaps when the input is within.
    ///
    /// `tolerance` (in value-space) of a snap target. Outside that band
    /// the input is returned (clamped). Use this for "magnetic" sliders
    /// where the thumb glides freely until it gets near a snap point.
    ///
    /// `tolerance` is taken in absolute value-space, so for a strategy
    /// over `0...1` a tolerance of `0.005` snaps when the input is
    /// within 0.5% of a target.
    func magneticallySnapped(
        _ value: Value,
        in range: ClosedRange<Value>,
        tolerance: Value
    ) -> Value {
        let clamped = SnapStrategy.clamp(value, to: range)
        guard tolerance >= 0,
            let target = nearestTarget(to: clamped, in: range)
        else {
            return clamped
        }
        return abs(clamped - target) <= tolerance ? target : clamped
    }

    /// All snap targets that lie inside `range`, sorted ascending.
    ///
    /// Empty when the strategy is ``none`` or has no usable targets.
    ///
    /// Useful for rendering tick marks on top of a track. For
    /// ``frequency(step:anchor:)`` the result is generated lazily within
    /// the range; callers should not request targets over an unbounded
    /// range — pass real bounds.
    func snapTargets(in range: ClosedRange<Value>) -> [Value] {
        guard range.lowerBound <= range.upperBound else { return [] }
        switch self {
            case .none:
                return []

            case .frequency(let step, let anchor):
                guard step > 0 else { return [] }
                let lo = range.lowerBound
                let hi = range.upperBound
                // Smallest n with anchor + n*step >= lo, largest with <= hi.
                let nLo = ((lo - anchor) / step).rounded(.up)
                let nHi = ((hi - anchor) / step).rounded(.down)
                guard nHi >= nLo else { return [] }
                var out: [Value] = []
                var n = nLo
                while n <= nHi {
                    let v = anchor + n * step
                    // Floating-point drift can leave us a hair outside; clamp.
                    if v >= lo && v <= hi {
                        out.append(v)
                    }
                    n += 1
                }
                return out

            case .fixed(let positions):
                return
                    positions
                    .filter { $0 >= range.lowerBound && $0 <= range.upperBound }
                    .sorted()
        }
    }

    // MARK: - Helpers

    private static func clamp(
        _ value: Value, to range: ClosedRange<Value>
    ) -> Value {
        if value < range.lowerBound { return range.lowerBound }
        if value > range.upperBound { return range.upperBound }
        return value
    }

    /// Nearest snap target to `value` inside `range`, or `nil` when the.
    ///
    /// strategy yields no targets. Out-of-range frequency multiples are
    /// clamped to the bound; out-of-range fixed positions are filtered.
    private func nearestTarget(
        to value: Value, in range: ClosedRange<Value>
    ) -> Value? {
        switch self {
            case .none:
                return nil

            case .frequency(let step, let anchor):
                guard step > 0 else { return nil }
                let snapped = (((value - anchor) / step).rounded()) * step + anchor
                return SnapStrategy.clamp(snapped, to: range)

            case .fixed(let positions):
                let valid =
                    positions
                    .filter { $0 >= range.lowerBound && $0 <= range.upperBound }
                guard !valid.isEmpty else { return nil }
                return valid.min(by: { abs($0 - value) < abs($1 - value) })
        }
    }
}
