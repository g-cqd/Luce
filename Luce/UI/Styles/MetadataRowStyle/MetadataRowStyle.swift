import SwiftUI

/// Paints a single label/value row inside the inspector's metadata.
///
/// stack. Shell resolves formatting; style decides typography and
/// arrangement.
@MainActor @preconcurrency
protocol MetadataRowStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = MetadataRowStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
