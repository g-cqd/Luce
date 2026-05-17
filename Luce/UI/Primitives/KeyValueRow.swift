import SwiftUI

/// A compact, read-only metadata row: a muted key on the leading edge and a.
///
/// monospaced-digit value on the trailing edge. Built on `LabeledRow` so the
/// alignment / wrapping behavior matches the rest of the inspector layout.
///
/// Typical use
/// -----------
/// ```swift
/// KeyValueRow("ISO", value: "100")
/// KeyValueRow("Shutter", value: "1/250s")
/// KeyValueRow("Focal length", value: focalLength.map { "\($0)mm" })
/// ```
///
/// Passing `nil` for `value` renders an em-dash placeholder (`—`) so rows
/// stay visually aligned even when metadata is unavailable.
struct KeyValueRow: View {
    let key: LocalizedStringKey
    let value: String?
    var valueFont: Font

    init(
        _ key: LocalizedStringKey,
        value: String?,
        valueFont: Font = .body.monospacedDigit()
    ) {
        self.key = key
        self.value = value
        self.valueFont = valueFont
    }

    var body: some View {
        LabeledRow(key) {
            Text(value ?? "—")
                .font(valueFont)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}
