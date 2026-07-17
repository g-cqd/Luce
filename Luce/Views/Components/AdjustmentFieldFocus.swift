import SwiftUI

/// Carries the focused state of the currently-focused adjustment text
/// field. `.focusedValue` propagates only the modifier on the actively
/// focused view, so attaching on every `ValueSlider` is safe — the
/// reader sees a non-nil value only while one of those fields is focused.
///
/// Lets a single ancestor attach one keyboard toolbar instead of every
/// slider attaching its own (SwiftUI accumulates them, producing one
/// Done button per text field).
///
/// Value is `Bool` (Equatable), NOT `() -> Void`. Publishing a fresh
/// closure from every body eval creates a `@FocusedValue` change storm
/// (closures don't diff), the observer re-renders on every CA commit,
/// MALLOC_SMALL bleeds linearly until jetsam. Dismissal is dispatched
/// via `UIResponder.resignFirstResponder` instead.
extension FocusedValues {
    @Entry var adjustmentFieldFocused: Bool?
}
