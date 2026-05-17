import SwiftUI

/// A small, accent-tinted pill used to surface terse state — "Modified",.
///
/// "Exporting…", "New", "HEIF HDR". The chip is purely informational; it
/// is not interactive.
///
/// `StatusChip` is the **shell** in the four-part style machine: it owns
/// the public initializer and the semantic inputs, then delegates
/// rendering to whatever `StatusChipStyle` is installed in the
/// environment. The default resolves to `DefaultStatusChipStyle`, which
/// reproduces the pre-refactor pixels verbatim.
///
/// Typography, tinted-fill opacity, and padding live in
/// `DefaultStatusChipStyle`. To author a new look, supply a custom
/// `StatusChipStyle` and apply it with `.statusChipStyle(...)`.
struct StatusChip: View {
    let text: String
    var systemImage: String?

    @Environment(\.statusChipStyle) private var style

    init(_ text: String, systemImage: String? = nil) {
        self.text = text
        self.systemImage = systemImage
    }

    var body: some View {
        AnyView(
            style.makeBody(
                configuration: StatusChipStyleConfiguration(
                    text: text,
                    systemImage: systemImage
                )
            )
        )
    }
}
