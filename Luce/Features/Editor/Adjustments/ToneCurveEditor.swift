import SwiftUI

/// Interactive four-channel tone-curve editor (composite + R/G/B).
///
/// The graph mirrors what `ToneCurveEffect` renders: the drawn curve is
/// sampled from the *same* Vandermonde LUT the effect bakes, so the line
/// the user shapes matches the pixels. Handle drags route through
/// `AdjustmentPresenter.updateToneCurve`, which enqueues a live preview and
/// debounces the history commit so a drag is one undo step.
struct ToneCurveEditor: View {
    let adjustments: AdjustmentPresenter

    @State private var channel: Channel = .composite

    /// Selectable curve channel. `keyPath` targets the matching
    /// `ToneCurveData` field; `tint` colors the graph line and handles.
    enum Channel: String, CaseIterable, Identifiable {
        case composite = "RGB"
        case red = "Red"
        case green = "Green"
        case blue = "Blue"

        var id: String { rawValue }

        var keyPath: WritableKeyPath<ToneCurveData, ToneCurveChannel> {
            switch self {
                case .composite: \ToneCurveData.composite
                case .red: \ToneCurveData.red
                case .green: \ToneCurveData.green
                case .blue: \ToneCurveData.blue
            }
        }

        var tint: Color {
            switch self {
                case .composite: .primary
                case .red: .red
                case .green: .green
                case .blue: .blue
            }
        }
    }

    private var outputs: [Float] {
        adjustments.toneCurveOutputs(for: channel.keyPath)
    }

    /// Subsampled Vandermonde LUT (the renderer's exact curve) for a smooth
    /// drawn line — 256 samples is overkill for a ~300 pt graph.
    private var curveSamples: [Float] {
        let full = ToneCurveEffect.lut(for: ToneCurveChannel(outputs: outputs))
        guard full.count > 1 else { return outputs }
        var line = stride(from: 0, to: full.count, by: 4).map { full[$0] }
        line.append(full[full.count - 1])
        return line
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tone Curve")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button {
                    adjustments.resetToneCurve(channel: channel.keyPath)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(outputs == ToneCurveChannel.identity.outputs)
                .accessibilityLabel("Reset \(channel.rawValue) curve")
            }

            Picker("Channel", selection: $channel) {
                ForEach(Channel.allCases) { channel in
                    Text(channel.rawValue).tag(channel)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Tone curve channel")

            ToneCurveGraph(
                outputs: outputs,
                curveSamples: curveSamples,
                tint: channel.tint,
                onChange: { index, output in
                    adjustments.updateToneCurve(
                        channel: channel.keyPath, pointIndex: index, output: output)
                },
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )
        }
    }
}

// MARK: - Graph

/// The draggable curve canvas: a grid, the identity diagonal, the current
/// curve, and five column-locked handles (fixed input x, draggable output
/// y). A drag anywhere grabs the nearest column, matching how every
/// point-curve editor behaves.
private struct ToneCurveGraph: View {
    let outputs: [Float]
    let curveSamples: [Float]
    let tint: Color
    let onChange: (Int, Float) -> Void
    let onEditingChanged: (Bool) -> Void

    @State private var draggingIndex: Int?

    /// Fixed input positions of the five control points.
    private static let inputs: [CGFloat] = [0, 0.25, 0.5, 0.75, 1.0]

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Canvas { context, canvasSize in
                    draw(in: &context, size: canvasSize)
                }

                ForEach(0..<min(outputs.count, Self.inputs.count), id: \.self) { index in
                    Circle()
                        .fill(tint)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.25), radius: 1)
                        .position(
                            x: Self.inputs[index] * size.width,
                            y: (1 - CGFloat(outputs[index])) * size.height
                        )
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        let index: Int
                        if let dragging = draggingIndex {
                            index = dragging
                        } else {
                            index = Self.nearestIndex(toX: value.startLocation.x, width: size.width)
                            draggingIndex = index
                            onEditingChanged(true)
                        }
                        let output = Float(
                            max(0, min(1, 1 - value.location.y / max(size.height, 1))))
                        onChange(index, output)
                    }
                    .onEnded { _ in
                        draggingIndex = nil
                        onEditingChanged(false)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Tone curve")
            .accessibilityHint("Drag a column to shape the curve")
        }
        .frame(height: 220)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        // Quarter grid.
        var grid = Path()
        for fraction in stride(from: 0.0, through: 1.0, by: 0.25) {
            let x = CGFloat(fraction) * size.width
            let y = CGFloat(fraction) * size.height
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(grid, with: .color(.secondary.opacity(0.15)), lineWidth: 0.5)

        // Identity diagonal (bottom-left → top-right).
        var diagonal = Path()
        diagonal.move(to: CGPoint(x: 0, y: size.height))
        diagonal.addLine(to: CGPoint(x: size.width, y: 0))
        context.stroke(
            diagonal,
            with: .color(.secondary.opacity(0.35)),
            style: StrokeStyle(lineWidth: 0.5, dash: [3, 3])
        )

        // Current curve.
        guard curveSamples.count > 1 else { return }
        var curve = Path()
        let lastIndex = curveSamples.count - 1
        for index in curveSamples.indices {
            let x = CGFloat(index) / CGFloat(lastIndex) * size.width
            let y = (1 - CGFloat(curveSamples[index])) * size.height
            if index == 0 {
                curve.move(to: CGPoint(x: x, y: y))
            } else {
                curve.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(curve, with: .color(tint), lineWidth: 2)
    }

    private static func nearestIndex(toX x: CGFloat, width: CGFloat) -> Int {
        guard width > 0 else { return 0 }
        let fraction = x / width
        var best = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for index in inputs.indices {
            let distance = abs(inputs[index] - fraction)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }
}
