import SwiftUI

/// Bare `Label`-trigger for the more-menu. No padding or colour —
/// callers wrap it inside a `Menu` and pick a label style.
struct DefaultMoreMenuStyle: MoreMenuStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration.title, systemImage: configuration.systemImage)
    }
}

#Preview("MoreMenu · trigger") {
    PreviewSurface(.plain) {
        HStack(spacing: 24) {
            DefaultMoreMenuStyle().makeBody(
                configuration: MoreMenuStyleConfiguration(
                    title: "More", systemImage: "ellipsis.circle"
                ))
            DefaultMoreMenuStyle().makeBody(
                configuration: MoreMenuStyleConfiguration(
                    title: "More", systemImage: "ellipsis.circle"
                )
            )
            .labelStyle(.iconOnly)
        }
    }
}
