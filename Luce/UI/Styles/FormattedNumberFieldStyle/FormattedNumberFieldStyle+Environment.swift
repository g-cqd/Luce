import SwiftUI

extension EnvironmentValues {
    @Entry var formattedNumberFieldStyle: any FormattedNumberFieldStyle =
        DefaultFormattedNumberFieldStyle()
}

extension View {
    /// Apply a `FormattedNumberFieldStyle` to every
    /// `FormattedNumberField` in this subtree. Usage mirrors
    /// `.textFieldStyle(.roundedBorder)`.
    func formattedNumberFieldStyle(_ style: some FormattedNumberFieldStyle) -> some View {
        environment(\.formattedNumberFieldStyle, style)
    }
}

extension FormattedNumberFieldStyle where Self == DefaultFormattedNumberFieldStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFormattedNumberFieldStyle { .init() }
}
