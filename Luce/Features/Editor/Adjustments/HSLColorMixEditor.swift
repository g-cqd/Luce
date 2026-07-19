import SwiftUI

/// Per-band HSL "Color Mix" editor: pick one of the eight hue bands, then
/// shape its hue / saturation / luminance. Bindings route through
/// `AdjustmentPresenter.hslBinding`, which enqueues a live preview and
/// debounces the history commit so a slider drag is a single undo step.
struct HSLColorMixEditor: View {
    let adjustments: AdjustmentPresenter

    @State private var band: HSLBand = .red

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Color Mix")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button {
                    adjustments.resetHSLBand(band)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(adjustments.isHSLBandIdentity(band))
                .accessibilityLabel("Reset \(band.rawValue.capitalized) band")
            }

            bandSelector

            ValueSlider(
                title: "Hue",
                value: adjustments.hslBinding(band, \.hue),
                range: EditParameters.unitRange,
                baseline: 0,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            ValueSlider(
                title: "Saturation",
                value: adjustments.hslBinding(band, \.saturation),
                range: EditParameters.unitRange,
                baseline: 0,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            ValueSlider(
                title: "Luminance",
                value: adjustments.hslBinding(band, \.luminance),
                range: EditParameters.unitRange,
                baseline: 0,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )
        }
    }

    private var bandSelector: some View {
        HStack(spacing: 6) {
            ForEach(HSLBand.allCases, id: \.self) { candidate in
                Button {
                    band = candidate
                } label: {
                    Circle()
                        .fill(Self.swatch(for: candidate))
                        .frame(width: 22, height: 22)
                        .overlay(
                            Circle().stroke(.primary, lineWidth: band == candidate ? 2 : 0)
                        )
                        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 0.5))
                        // A dot marks a band the user has already touched, so
                        // an edit tucked behind a non-selected swatch stays
                        // discoverable.
                        .overlay(alignment: .topTrailing) {
                            if !adjustments.isHSLBandIdentity(candidate) {
                                Circle()
                                    .fill(.primary)
                                    .frame(width: 5, height: 5)
                                    .offset(x: 1, y: -1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(candidate.rawValue.capitalized)
                .accessibilityAddTraits(band == candidate ? [.isSelected] : [])
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Representative swatch colour for a band, from its center hue.
    private static func swatch(for band: HSLBand) -> Color {
        Color(hue: Double(band.centerHue / 360), saturation: 0.75, brightness: 0.95)
    }
}
