import SwiftUI

/// Stack of `CapabilityRow`s for a set of presentations, preserving the
/// order supplied by the caller.
struct CapabilityList: View {
    let presentations: [PhotoCapabilityPresentation]

    var body: some View {
        ForEach(presentations) { presentation in
            CapabilityRow(presentation: presentation)
        }
    }
}

/// Single capability entry with an availability glyph, title, status text,
/// and a secondary explanation line.
///
/// Declared internal because `PhotoCapabilityPresentation` — the model it
/// surfaces — is internal to the `Luce` app target. Widen both if this ever
/// needs to cross a module boundary.
struct CapabilityRow: View {
    let presentation: PhotoCapabilityPresentation

    init(presentation: PhotoCapabilityPresentation) {
        self.presentation = presentation
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: presentation.isAvailable ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(presentation.isAvailable ? .green : .secondary)
                    .accessibilityHidden(true)
                Text(presentation.title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text(presentation.isAvailable ? "Available" : "Unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(presentation.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
