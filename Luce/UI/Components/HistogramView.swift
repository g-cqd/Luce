import SwiftUI

/// Compact RGB + luminance histogram overlay drawn via SwiftUI `Canvas`.
///
/// Translucent so it sits comfortably over the photo canvas without
/// obscuring detail. Each channel renders as a filled area chart at
/// 35% opacity using its semantic color, plus the luminance envelope
/// in a neutral white outline.
///
/// Apple sample reference: *Specifying histograms with vImage*. The
/// `HistogramComputer` produces the bin counts; this view only paints.
struct HistogramView: View {

    let histogram: ImageHistogram

    var body: some View {
        Canvas { context, size in
            let peak = max(CGFloat(histogram.peak), 1)
            let stepX = size.width / 256.0

            paint(
                channel: histogram.red, into: &context,
                size: size, peak: peak, stepX: stepX,
                color: .red
            )
            paint(
                channel: histogram.green, into: &context,
                size: size, peak: peak, stepX: stepX,
                color: .green
            )
            paint(
                channel: histogram.blue, into: &context,
                size: size, peak: peak, stepX: stepX,
                color: .blue
            )

            // Luminance as a thin outline over the RGB fills.
            var lumaPath = Path()
            lumaPath.move(to: CGPoint(x: 0, y: size.height))
            for (i, count) in histogram.luminance.enumerated() {
                let h = size.height * (CGFloat(count) / peak)
                lumaPath.addLine(to: CGPoint(x: CGFloat(i) * stepX, y: size.height - h))
            }
            lumaPath.addLine(to: CGPoint(x: size.width, y: size.height))
            context.stroke(lumaPath, with: .color(.white.opacity(0.85)), lineWidth: 1)
        }
        .frame(height: 56)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        .padding(8)
        .accessibilityHidden(true)  // decorative; the data isn't novel info.
    }

    private func paint(
        channel: [UInt],
        into context: inout GraphicsContext,
        size: CGSize,
        peak: CGFloat,
        stepX: CGFloat,
        color: Color
    ) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        for (i, count) in channel.enumerated() {
            let h = size.height * (CGFloat(count) / peak)
            path.addLine(to: CGPoint(x: CGFloat(i) * stepX, y: size.height - h))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        context.fill(path, with: .color(color.opacity(0.35)))
    }
}

#Preview("Empty") {
    HistogramView(histogram: .empty)
        .padding()
        .background(.gray.opacity(0.4))
}
