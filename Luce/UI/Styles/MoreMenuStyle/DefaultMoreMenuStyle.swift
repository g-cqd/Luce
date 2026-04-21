import SwiftUI

/// Phase-0 baseline — `Label(title, systemImage:)` exactly as the
/// pre-refactor `MoreMenu` rendered its trigger. No token changes
/// needed (the `ellipsis.circle` trigger was a system `Label` with no
/// padding / color literals).
struct DefaultMoreMenuStyle: MoreMenuStyle {

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration.title, systemImage: configuration.systemImage)
    }
}
