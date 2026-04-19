import SwiftUI

/// A small, accent-tinted pill used to surface terse state — "Modified",
/// "Exporting…", "New", "HEIF HDR". The chip is purely informational; it is
/// not interactive.
///
/// The caller chooses the tint via `.tint` — the chip reads the ambient tint
/// from the environment and fills its background at low opacity. Callers may
/// supply an optional SF Symbol on the leading edge.
///
/// Typography is `.caption2.weight(.semibold)` with an upper-case
/// transformation, matching Apple's stock badge aesthetic.
struct StatusChip: View {

    let text: String
    var systemImage: String?

    init(_ text: String, systemImage: String? = nil) {
        self.text = text
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.4)
        }
        .foregroundStyle(.tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(.tint.opacity(0.15))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}
