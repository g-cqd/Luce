import SwiftUI

/// Paints a single row of the in-app `SettingsGuideSheet` — either a.
///
/// setting entry or a glossary term. Shell resolves level-selected
/// copy; style owns typography, spacing, and the optional
/// range-chip / italic-note chrome.
@MainActor @preconcurrency
protocol GuideRowStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = GuideRowStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
