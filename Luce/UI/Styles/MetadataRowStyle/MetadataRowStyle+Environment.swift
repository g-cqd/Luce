import SwiftUI

extension EnvironmentValues {
    @Entry var metadataRowStyle: any MetadataRowStyle = DefaultMetadataRowStyle()
}

extension View {
    /// Apply a `MetadataRowStyle` to every `MetadataRow` in this subtree.
    func metadataRowStyle(_ style: some MetadataRowStyle) -> some View {
        environment(\.metadataRowStyle, style)
    }
}

extension MetadataRowStyle where Self == DefaultMetadataRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultMetadataRowStyle { .init() }
}
