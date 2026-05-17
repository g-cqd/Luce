import SwiftUI

/// Paints a titled section inside the inspector's metadata stack.
///
/// Shell resolves the header string and section body; style decides
/// header typography, inter-row spacing, and header-to-content gap.
@MainActor @preconcurrency
protocol MetadataSectionStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = MetadataSectionStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
