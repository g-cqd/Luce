#if DEBUG_STYLE_TEMPLATE
    import SwiftUI

    /// Semantic configuration bag passed to every `_TemplateStyle` implementation.
    ///
    /// Fields here are the **inputs the style needs to draw itself** — never raw
    /// paddings, colors, or radii. The shell translates presenter state into this
    /// struct; the style translates this struct into pixels using design tokens
    /// from the environment.
    ///
    /// # Replace markers
    ///
    /// ```text
    /// // REPLACE: add the semantic fields the concrete component exposes.
    /// //          Good: `label: String`, `isOn: Bool`, `severity: Severity`.
    /// //          Bad : `cornerRadius: CGFloat`, `backgroundColor: Color`.
    /// ```
    struct _TemplateStyleConfiguration {
        // REPLACE: semantic fields only — no presentation values.
        var label: String
        var isEnabled: Bool
    }
#endif
