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
struct AdjustmentFieldDismissActionKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var adjustmentFieldDismissAction: (() -> Void)? {
        get { self[AdjustmentFieldDismissActionKey.self] }
        set { self[AdjustmentFieldDismissActionKey.self] = newValue }
    }
}
