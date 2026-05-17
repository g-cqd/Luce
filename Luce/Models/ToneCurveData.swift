import CoreGraphics
import Foundation

/// Single-channel tone curve described by 5 control points.
///
/// Identity = a straight line from `(0, 0)` to `(1, 1)` sampled at
/// `[0.0, 0.25, 0.50, 0.75, 1.00]`. The user moves each control point's
/// `y` value (input position is fixed); a polynomial through the points
/// — fit via the Vandermonde method per Apple's *Applying tone curve
/// adjustments to images* sample — gives the smooth curve applied to
/// pixel values.
///
/// `controlPointCount = 5` matches the Apple sample: enough degrees of
/// freedom to express a believable S-curve / film toe / shadow lift,
/// few enough that the editor UI stays uncluttered. We keep the count
/// fixed so the per-channel struct stays Codable / Equatable / value-
/// comparable without bespoke serialization.
nonisolated struct ToneCurveChannel: Sendable, Equatable, Codable {
    /// Output values at fixed input positions.
    ///
    /// `[0.0, 0.25, 0.50, 0.75, 1.00]`. Identity is the same array as
    /// the inputs, so identity = `[0, 0.25, 0.5, 0.75, 1.0]`.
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

    /// Control points the curve editor and the polynomial fit share.
    /// `nonisolated` so the polynomial routine can evaluate from a
    /// detached task without an actor hop.
    nonisolated func points() -> [CGPoint] {
        zip(Self.inputs, outputs).map { CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)) }
    }
}

/// Per-RGB + composite tone curve.
///
/// The four channels are evaluated
/// independently when fed into the pipeline; identity channels are
/// skipped at composite time so the pipeline pays nothing when the user
/// hasn't touched the curve.
nonisolated struct ToneCurveData: Sendable, Equatable, Codable {
    /// Applied to all channels equally — the "RGB" curve in editor UIs.
    ///
    /// Composed *before* the per-channel curves.
    var composite: ToneCurveChannel

    /// Per-channel curves.
    ///
    /// Often used to colour-grade highlights /
    /// shadows by lifting / dragging individual channels.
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
