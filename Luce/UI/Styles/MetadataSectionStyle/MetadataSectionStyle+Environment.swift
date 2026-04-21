import SwiftUI

extension EnvironmentValues {
    @Entry var metadataSectionStyle: any MetadataSectionStyle = DefaultMetadataSectionStyle()
}

extension View {
    /// Apply a `MetadataSectionStyle` to every `MetadataSection` in this
    /// subtree.
    func metadataSectionStyle(_ style: some MetadataSectionStyle) -> some View {
        environment(\.metadataSectionStyle, style)
    }
}

extension MetadataSectionStyle where Self == DefaultMetadataSectionStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultMetadataSectionStyle { .init() }
}
