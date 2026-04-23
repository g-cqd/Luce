import SwiftUI

/// Picker that chooses how a preset should be saved — either with
/// **absolute** values (applied verbatim) or as a **diff** from the
/// source photo's baseline (so warming, exposure, and other per-image
/// offsets travel between photos correctly).
///
/// The shell owns the `Binding<PresetMode>`. All visual treatment —
/// picker shape (inline list, segmented, radio cards), footer copy,
/// icons — is delegated to `PresetSaveModeSelectorStyle`.
struct PresetSaveModeSelector: View {

    @Binding var mode: PresetMode

    @Environment(\.presetSaveModeSelectorStyle) private var style

    var body: some View {
        let configuration = PresetSaveModeSelectorStyleConfiguration(
            mode: mode,
            setMode: { mode = $0 }
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}

#Preview("PresetSaveModeSelector · absolute") {
    @Previewable @State var mode: PresetMode = .absolute
    Form {
        PresetSaveModeSelector(mode: $mode)
    }
}

#Preview("PresetSaveModeSelector · diff") {
    @Previewable @State var mode: PresetMode = .diff
    Form {
        PresetSaveModeSelector(mode: $mode)
    }
    .preferredColorScheme(.dark)
}
