import SwiftUI

/// A fully custom-drawn slider with its own drag gesture, axis support,
/// and pluggable snapping.
///
/// The simplest form mirrors SwiftUI's native `Slider` exactly:
///
/// ```swift
/// CustomSlider(value: $x)                          // 0…1, free drag
/// CustomSlider(value: $x, in: -1...1)              // any range
/// CustomSlider(value: $x, in: 0...100, step: 5)    // discrete steps
/// CustomSlider(value: $x, in: 0...1) { editing in  // edit notifications
///     print("editing: \(editing)")
/// }
/// ```
///
/// The extended form adds an explicit ``SnapStrategy`` and an axis:
///
/// ```swift
/// CustomSlider(
///     value: $quality,
///     in: 0...1,
///     snap: .fixed(positions: [0.25, 0.5, 0.7, 0.9, 1.0])
/// )
///
/// CustomSlider(value: $gain, in: -1...1, snap: .frequency(step: 0.1))
///     .frame(width: 32, height: 240)               // vertical via frame
/// ```
///
/// Visuals are owned by the ambient ``CustomSliderStyle``. Behaviour —
/// drag gesture, hit-testing, value clamping, snapping, axis inversion —
/// stays here so styles cannot accidentally drop them.
///
/// # Generic over `BinaryFloatingPoint`
///
/// Bind `Float`, `Double`, or `CGFloat` directly. Internally values are
/// bridged through `Double` for geometry math and converted back on
/// commit, mirroring the bridge used by `ValueSlider`.
struct CustomSlider<V: BinaryFloatingPoint>: View
where V.Stride: BinaryFloatingPoint, V: Sendable {
    @Binding private var value: V
    private let bounds: ClosedRange<V>
    private let snap: SnapStrategy<V>
    private let axis: Axis
    private let onEditingChanged: (Bool) -> Void

    @Environment(\.customSliderStyle) private var style

    @State private var isDragging = false

    // Default thickness for the dimension perpendicular to the axis.
    // Callers override either dimension via `.frame(...)` after the fact.
    private static var defaultThickness: CGFloat { 32 }

    // MARK: - Initialisers (native `Slider`-shaped)

    /// Free-drag slider over `bounds`.
    ///
    /// Mirrors
    /// `Slider(value:in:onEditingChanged:)`.
    init(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self._value = value
        self.bounds = bounds
        self.snap = .none
        self.axis = .horizontal
        self.onEditingChanged = onEditingChanged
    }

    /// Stepped slider over `bounds`.
    ///
    /// Mirrors
    /// `Slider(value:in:step:onEditingChanged:)`. The step value is
    /// bridged to a ``SnapStrategy/frequency(step:anchor:)`` anchored at
    /// the lower bound, matching native behaviour.
    init(
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self._value = value
        self.bounds = bounds
        self.snap = .frequency(step: V(step), anchor: bounds.lowerBound)
        self.axis = .horizontal
        self.onEditingChanged = onEditingChanged
    }

    // MARK: - Initialiser (extended)

    /// Slider with an explicit ``SnapStrategy`` and configurable axis.
    ///
    /// The simplest form (``SnapStrategy/none`` + `.horizontal`) is
    /// equivalent to the native-shaped init.
    init(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        snap: SnapStrategy<V>,
        axis: Axis = .horizontal,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self._value = value
        self.bounds = bounds
        self.snap = snap
        self.axis = axis
        self.onEditingChanged = onEditingChanged
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let length = axisLength(of: size)
            let thickness = axisThickness(of: size)
            let progress = Self.progress(for: value, in: bounds)
            let thumbOffset = Self.thumbOffset(
                progress: progress, length: length, axis: axis
            )
            let snapTargets = snap.snapTargets(in: bounds)
            let snapOffsets: [CGFloat] = snapTargets.map { target in
                let p = Self.progress(for: target, in: bounds)
                return Self.thumbOffset(progress: p, length: length, axis: axis)
            }

            let configuration = CustomSliderStyleConfiguration(
                progress: progress,
                axis: axis,
                isDragging: isDragging,
                length: length,
                thickness: thickness,
                thumbOffset: thumbOffset,
                snapOffsets: snapOffsets
            )

            style.makeBody(configuration: configuration)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(dragGesture(length: length))
        }
        .frame(
            maxWidth: axis == .horizontal ? .infinity : Self.defaultThickness,
            maxHeight: axis == .vertical ? .infinity : Self.defaultThickness
        )
        .accessibilityElement(children: .ignore)
        .accessibilityValue(String(format: "%.2f", Double(value)))
        .accessibilityAdjustableAction { direction in
            adjust(direction)
        }
    }

    // MARK: - Drag

    private func dragGesture(length: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { drag in
                if !isDragging {
                    isDragging = true
                    onEditingChanged(true)
                }
                commit(locationAlongAxis: drag.location, length: length)
            }
            .onEnded { drag in
                commit(locationAlongAxis: drag.location, length: length)
                isDragging = false
                onEditingChanged(false)
            }
    }

    /// Convert a gesture location into a value, snap it, and write back.
    private func commit(locationAlongAxis point: CGPoint, length: CGFloat) {
        guard length > 0 else { return }
        let raw = axisLocation(of: point)
        let rawFraction = Double(raw / length)
        // Vertical convention: `0` at the bottom, `1` at the top — invert
        // the gesture's top-down coordinate so values increase upward,
        // matching common audio/EQ slider feel.
        let progress: Double = {
            switch axis {
                case .horizontal: rawFraction
                case .vertical: 1 - rawFraction
            }
        }()
        let clampedProgress = min(max(progress, 0), 1)
        let span = bounds.upperBound - bounds.lowerBound
        let raw01 = bounds.lowerBound + V(clampedProgress) * span
        let snapped = snap.snapped(raw01, in: bounds)
        if snapped != value {
            value = snapped
        }
    }

    // MARK: - Accessibility increments

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let span = bounds.upperBound - bounds.lowerBound
        // Use the snap step when available, otherwise 1/20th of the span.
        let increment: V
        switch snap {
            case .none:
                increment = span / 20
            case .frequency(let step, _):
                increment = step
            case .fixed(let positions):
                let sorted =
                    positions
                    .filter { $0 >= bounds.lowerBound && $0 <= bounds.upperBound }
                    .sorted()
                guard !sorted.isEmpty else {
                    increment = span / 20
                    break
                }
                let target: V?
                switch direction {
                    case .increment:
                        target = sorted.first(where: { $0 > value })
                    case .decrement:
                        target = sorted.last(where: { $0 < value })
                    @unknown default:
                        target = nil
                }
                if let target {
                    value = target
                }
                return
        }
        switch direction {
            case .increment:
                value = min(value + increment, bounds.upperBound)
            case .decrement:
                value = max(value - increment, bounds.lowerBound)
            @unknown default:
                break
        }
    }

    // MARK: - Axis helpers

    private func axisLength(of size: CGSize) -> CGFloat {
        axis == .horizontal ? size.width : size.height
    }

    private func axisThickness(of size: CGSize) -> CGFloat {
        axis == .horizontal ? size.height : size.width
    }

    private func axisLocation(of point: CGPoint) -> CGFloat {
        axis == .horizontal ? point.x : point.y
    }

    // MARK: - Pure math (exposed for tests)

    /// 0…1 progress fraction from `bounds.lowerBound` to.
    ///
    /// `bounds.upperBound`. Independent of axis direction.
    static func progress(
        for value: V, in bounds: ClosedRange<V>
    ) -> Double {
        let span = bounds.upperBound - bounds.lowerBound
        guard span > 0 else { return 0 }
        let raw = (value - bounds.lowerBound) / span
        return min(max(Double(raw), 0), 1)
    }

    /// Axis-relative offset for a given progress fraction.
    ///
    /// `0` is the
    /// leading (horizontal) or top (vertical) edge; `length` is the
    /// trailing (horizontal) or bottom (vertical) edge. For vertical the
    /// fraction is inverted so progress increases upward.
    static func thumbOffset(
        progress: Double, length: CGFloat, axis: Axis
    ) -> CGFloat {
        let p = min(max(progress, 0), 1)
        switch axis {
            case .horizontal:
                return CGFloat(p) * length
            case .vertical:
                return (1 - CGFloat(p)) * length
        }
    }
}
