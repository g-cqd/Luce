import CoreGraphics
import Foundation

/// Single-channel tone curve described by 5 fixed-x control points.
/// The user moves each point's `y`; a Vandermonde-fit polynomial
/// through them produces the smooth curve. See Apple sample *Applying
/// tone curve adjustments to images*.
///
/// `controlPointCount = 5` matches the Apple sample — enough freedom
/// for S-curve / film toe / shadow lift, few enough to keep the editor
/// UI uncluttered. Fixed count keeps the struct trivially Codable /
/// Equatable.
nonisolated struct ToneCurveChannel: Sendable, Equatable, Codable {
    /// Output values at the fixed input positions
    /// `[0.0, 0.25, 0.50, 0.75, 1.00]`. Identity = the same array.
    var outputs: [Float]

    nonisolated static let controlPointCount = 5

    nonisolated static let inputs: [Float] = [0.00, 0.25, 0.50, 0.75, 1.00]

    nonisolated static let identity = ToneCurveChannel(outputs: inputs)

    /// Whether this channel's curve differs from identity at any point.
    var isIdentity: Bool {
        guard outputs.count == Self.controlPointCount else { return false }
        for i in 0..<Self.controlPointCount where abs(outputs[i] - Self.inputs[i]) > 1e-4 {
            return false
        }
        return true
    }

    /// Shared by the curve editor and the polynomial fit.
    /// `nonisolated` so the fit can evaluate from a detached task.
    nonisolated func points() -> [CGPoint] {
        zip(Self.inputs, outputs).map { CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)) }
    }
}

/// Composite + per-RGB tone curves. Each channel is evaluated
/// independently; identity channels are skipped at composite time so
/// untouched curves cost nothing.
nonisolated struct ToneCurveData: Sendable, Equatable, Codable {
    /// Applied to all channels equally — the "RGB" curve in editor
    /// UIs. Composed *before* the per-channel curves.
    var composite: ToneCurveChannel

    /// Per-channel curves for highlight / shadow colour grading.
    var red: ToneCurveChannel
    var green: ToneCurveChannel
    var blue: ToneCurveChannel

    nonisolated static let identity = ToneCurveData(
        composite: .identity,
        red: .identity,
        green: .identity,
        blue: .identity
    )

    var isIdentity: Bool {
        composite.isIdentity && red.isIdentity && green.isIdentity && blue.isIdentity
    }
}
