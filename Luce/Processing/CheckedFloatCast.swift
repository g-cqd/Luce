//
//  CheckedFloatCast.swift
//  Luce
//
//  Finiteness- and bounds-guarded floating-point to `Int` conversions.
//  Prevents runtime traps on NaN, ±∞, or out-of-range values arriving from
//  untrusted DNG metadata, canvas transforms, or shader parameters.
//

/// Finiteness- and bounds-checked float-to-integer conversions recognized by `fcheck`.
nonisolated enum CheckedFloatCast {
    /// Clamps `value` to `bounds` and converts to `Int`, returning `fallback` when `value` is non-finite.
    @inline(__always)
    static func toInt(
        _ value: Double,
        clampingTo bounds: ClosedRange<Int>,
        fallback: Int? = nil
    ) -> Int {
        guard value.isFinite else { return fallback ?? bounds.lowerBound }
        let lower = Double(bounds.lowerBound)
        let upper = Double(bounds.upperBound)
        if value <= lower { return bounds.lowerBound }
        if value >= upper { return bounds.upperBound }
        return Int(value)
    }

    /// `Float` overload of ``toInt(_:clampingTo:fallback:)``.
    @inline(__always)
    static func toInt(
        _ value: Float,
        clampingTo bounds: ClosedRange<Int>,
        fallback: Int? = nil
    ) -> Int {
        toInt(Double(value), clampingTo: bounds, fallback: fallback)
    }
}
