import SwiftUI

/// Carries the dismiss action of the currently-focused adjustment text field.
///
/// `.focusedValue` only propagates the value of the modifier on the actively
/// focused view, so attaching it on every `AdjustmentSlider` is safe — the
/// reader sees a non-nil action only while one of those fields is focused.
///
/// This lets a single ancestor view attach one keyboard toolbar instead of
/// every slider attaching its own (which SwiftUI accumulates, producing one
/// Done button per text field in the panel).
/// Value is `Bool` (Equatable) — NOT `() -> Void`. Publishing a fresh closure
/// from every body eval creates a `@FocusedValue` change storm: SwiftUI can't
/// diff closures, so the observer re-renders on every CA commit, which
/// re-publishes, and memory (MALLOC_SMALL) bleeds linearly until jetsam.
/// Dismissal is dispatched via `UIResponder.resignFirstResponder` instead of
/// calling a per-field closure.
struct AdjustmentFieldDismissActionKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var adjustmentFieldFocused: Bool? {
        get { self[AdjustmentFieldDismissActionKey.self] }
        set { self[AdjustmentFieldDismissActionKey.self] = newValue }
    }
}
