import SwiftUI

/// Two-column key/value row used throughout `PhotoMetadataList`.
///
/// All visual chrome (typography, alignment, column widths) is delegated
/// to the ambient `MetadataRowStyle`.
struct MetadataRow: View {
    let label: String
    let value: String

    @Environment(\.metadataRowStyle) private var style

    init(_ label: String, value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        let configuration = MetadataRowStyleConfiguration(label: label, value: value)
        return AnyView(style.makeBody(configuration: configuration))
    }
}
