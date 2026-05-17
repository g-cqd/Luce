import SwiftUI

/// Semantic inputs for any `FormattedNumberFieldStyle`.
///
/// The configuration carries a `body` slot — the pre-composed
/// `TextField` with its format, binding, keyboard type, focus wiring,
/// and submission handling already attached. The style decorates this
/// body (font, color, alignment, padding, container chrome) but does
/// not rebuild the text input, matching the shape of SwiftUI's own
/// `TextFieldStyle.makeBody`.
struct FormattedNumberFieldStyleConfiguration {
    /// Accessibility label the shell already applied to `body`;
    /// re-exposed so a custom style can surface it (e.g. as a trailing
    /// caption next to the field).
    let accessibilityLabel: String
    /// Maximum fractional digits displayed.
    let fractionDigits: Int
    /// Rendered width the shell requested, in points.
    ///
    /// Default style
    /// applies this via `.frame(width:)`; a custom style may ignore
    /// it in favor of intrinsic sizing.
    let width: CGFloat
    /// Live focus state, published from the shell's `@FocusState` via a.
    ///
    /// `Binding<Bool>`-like read. Default style uses this to toggle
    /// the pill fill opacity between `0.05` (idle) and `0.1` (focused).
    let isFocused: Bool
    /// The `TextField`, pre-composed by the shell with the draft-aware.
    ///
    /// binding, number format, `.plain` textFieldStyle, keyboard type,
    /// `.focused(...)` wiring, and submit / unfocus handlers. Style
    /// implementations apply presentational modifiers (font, color,
    /// alignment, frame, padding, background) to this view.
    let body: AnyView
}
