import SwiftUI

/// Previews for `ExportScreen`. All previews run against in-memory fakes
/// (see `FakeServices.swift`) so nothing touches Metal, Photos, disk, or
/// `UserDefaults`.

// MARK: - Default

#Preview("Default — JPEG, no RAW") {
    ExportScreen(presenter: PresenterFixtures.exportPresenter())
}

// MARK: - With RAW

#Preview("With RAW — DNG sidecar available") {
    ExportScreen(
        presenter: PresenterFixtures.exportPresenter(
            capabilities: ExportCapabilities(hasRAWSource: true)
        )
    )
}

// MARK: - Failing

/// Tap the Export button in this preview to see the alert branch.
#Preview("Failing service") {
    ExportScreen(presenter: PresenterFixtures.exportPresenterFailing())
}
