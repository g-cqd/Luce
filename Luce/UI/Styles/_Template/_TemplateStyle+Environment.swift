#if DEBUG_STYLE_TEMPLATE
import SwiftUI

/// Environment key, modifier, and automatic accessor for `_TemplateStyle`.
///
/// The shell reads `@Environment(\.templateStyle)` at render time, so a
/// parent `.templateStyle(...)` call propagates the chosen style down the
/// tree exactly like `.buttonStyle(...)` does.
///
/// `any _TemplateStyle` is used as the erased environment value; the shell
/// dispatches to `makeBody(configuration:)` via a light `AnyView` wrapper
/// so call sites don't have to name the concrete style type.
extension EnvironmentValues {
    @Entry var templateStyle: any _TemplateStyle = Default_TemplateStyle()
}

extension View {
    /// Apply a `_TemplateStyle` to this subtree. Usage mirrors
    /// `.buttonStyle(.borderedProminent)`.
    func templateStyle(_ style: some _TemplateStyle) -> some View {
        environment(\.templateStyle, style)
    }
}

extension _TemplateStyle where Self == Default_TemplateStyle {
    /// The default system-styled variant. Equivalent to not applying any
    /// `.templateStyle` modifier.
    static var automatic: Default_TemplateStyle { Default_TemplateStyle() }
}
#endif
