import SwiftUI

/// Semantic inputs for any `PresetSaveModeSelectorStyle`.
///
/// The shell owns the `Binding<PresetMode>`; styles receive the current
/// selection plus a `setMode` callback that closes over it. Styles
/// choose the visual treatment (picker shape, radio rows, segmented
/// pills) and the explanatory copy per mode.
struct PresetSaveModeSelectorStyleConfiguration {
    /// Currently-selected preset save mode.
    let mode: PresetMode

    /// Invoked when the user picks a different mode.
    ///
    /// Styles forward
    /// directly from whichever control they render.
    let setMode: (PresetMode) -> Void
}
