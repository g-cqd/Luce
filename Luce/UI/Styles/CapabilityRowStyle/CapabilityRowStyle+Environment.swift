import SwiftUI

extension EnvironmentValues {
    @Entry var capabilityRowStyle: any CapabilityRowStyle = DefaultCapabilityRowStyle()
}

extension View {
    /// Apply a `CapabilityRowStyle` to every `CapabilityRow` in this
    /// subtree.
    func capabilityRowStyle(_ style: some CapabilityRowStyle) -> some View {
        environment(\.capabilityRowStyle, style)
    }
}

extension CapabilityRowStyle where Self == DefaultCapabilityRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultCapabilityRowStyle { .init() }
}
