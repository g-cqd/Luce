import SwiftUI

/// Paints a single row in the Presets list.
///
/// Shell provides the preset
/// name + tap action; style decides typography, subtitle copy, and any
/// trailing chrome.
@MainActor @preconcurrency
protocol PresetRowStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = PresetRowStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
