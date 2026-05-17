import SwiftUI

/// Semantic inputs for any `ValueSliderStyle`.
///
/// The configuration carries three pre-composed slots — `titleLabel`,
/// `field`, `slider` — each with its behavior already attached. The
/// style arranges them into a layout and decorates chrome (font,
/// spacing, slider tint) but does not rebuild interaction.
///
/// | Slot         | Shell pre-wires                                      |
/// |--------------|------------------------------------------------------|
/// | `titleLabel` | `Text(title)` + double-tap-to-reset gesture that     |
/// |              | snaps the binding to `baseline` and fires a haptic   |
/// |              | tick when the row is modified.                       |
/// | `field`      | `FormattedNumberField` with the clamped / snapped    |
/// |              | `Double` binding, accessibility label, fraction      |
/// |              | digits, and dynamic-type-scaled width.               |
/// | `slider`     | Native `Slider` with the double-bridged binding,     |
/// |              | range, optional step, and the editing-state handler  |
/// |              | that drives baseline-cross haptics.                  |
struct ValueSliderStyleConfiguration {
    /// Semantic title the shell was constructed with.
    ///
    /// Mirrors the
    /// `title` argument on `ValueSlider`. Exposed so a custom style can
    /// render the label elsewhere (e.g. as a trailing caption) without
    /// pulling it out of `titleLabel`.
    let title: String
    /// `true` when `value` differs from `baseline` beyond the shell's.
    ///
    /// epsilon. Styles use this to drive accented "modified" chrome —
    /// e.g. bolder title, accent dot, undo affordance.
    let isModified: Bool
    /// `Text(title)` with the double-tap-to-reset gesture pre-attached.
    ///
    /// Style applies font and color; the reset behavior cannot be
    /// accidentally dropped.
    let titleLabel: AnyView
    /// `FormattedNumberField` bound to the clamped / snapped commit.
    ///
    /// path. Style may apply layout (frame, alignment) but the field's
    /// own chrome is governed by the ambient `FormattedNumberFieldStyle`.
    let field: AnyView
    /// Native `Slider` pre-wired with the `Double` binding, range,.
    ///
    /// optional step, and the `onEditingChanged` handler that drives
    /// baseline-cross haptics. Style typically applies `.tint(...)` and
    /// nothing else.
    let slider: AnyView
    /// Optional per-parameter bypass toggle (F4).
    ///
    /// `nil` when the caller
    /// did not supply an `enabled:` binding — styles should render
    /// nothing in that case and preserve the pre-F4 layout. When non-
    /// nil, the view is a fully-composed `SliderEnableToggle` with its
    /// three-state binding already resolved; styles only need to place
    /// it in the layout.
    let enable: AnyView?
}
