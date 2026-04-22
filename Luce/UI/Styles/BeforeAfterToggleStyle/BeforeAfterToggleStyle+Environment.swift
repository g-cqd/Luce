import SwiftUI

/// Environment plumbing for `BeforeAfterToggleStyle`.
///
/// Default resolves to `DefaultBeforeAfterToggleStyle` so the initial
/// visual contract ships without call-site changes. Override at any
/// scope with `.beforeAfterToggleStyle(.automatic)` or
/// `.beforeAfterToggleStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var beforeAfterToggleStyle: any BeforeAfterToggleStyle = DefaultBeforeAfterToggleStyle()
}

extension View {
    /// Apply a `BeforeAfterToggleStyle` to every `BeforeAfterToggle`
    /// in this subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func beforeAfterToggleStyle(_ style: some BeforeAfterToggleStyle) -> some View {
        environment(\.beforeAfterToggleStyle, style)
    }
}

extension BeforeAfterToggleStyle where Self == DefaultBeforeAfterToggleStyle {
    /// The system default — identical to not applying any
    /// `.beforeAfterToggleStyle` modifier.
    static var automatic: DefaultBeforeAfterToggleStyle { .init() }
}
