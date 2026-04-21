import SwiftUI

/// Paints a single capability entry (availability glyph, title,
/// available/unavailable label, and secondary explanation) inside the
/// Inspector's capability list. `CapabilityList` itself is a pure
/// `ForEach` wrapper and has no style surface.
@MainActor @preconcurrency
protocol CapabilityRowStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = CapabilityRowStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
