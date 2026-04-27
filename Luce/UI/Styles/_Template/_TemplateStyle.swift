#if DEBUG_STYLE_TEMPLATE
    import SwiftUI

    /// Style protocol in the `ButtonStyle`-shaped four-part contract.
    ///
    /// Conforming types refine `makeBody(configuration:)` with the drawing the
    /// component should use. Conformance to `DynamicProperty` lets a style own
    /// `@Environment` / `@State` it needs during render.
    ///
    /// Mirrors `ButtonStyle`:
    ///
    /// ```swift
    /// protocol ButtonStyle {
    ///     associatedtype Body: View
    ///     @ViewBuilder @MainActor @preconcurrency
    ///     func makeBody(configuration: Configuration) -> Body
    ///     typealias Configuration = ButtonStyleConfiguration
    /// }
    /// ```
    @MainActor @preconcurrency
    protocol _TemplateStyle: DynamicProperty {
        associatedtype Body: View
        typealias Configuration = _TemplateStyleConfiguration

        @ViewBuilder @MainActor @preconcurrency
        func makeBody(configuration: Configuration) -> Body
    }
#endif
