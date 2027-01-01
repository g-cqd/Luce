#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `PresetSaveModeSelector` variant.
    ///
    /// Copy `makeBody` from `DefaultPresetSaveModeSelectorStyle` as a
    /// starting point, then diverge — swap the inline picker for radio
    /// cards with icons, or for a segmented control with copy underneath.
    ///
    /// # USER: craft your design here

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomPresetSaveModeSelectorStyle: PresetSaveModeSelectorStyle {
            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here. The shell guarantees
                // `configuration.setMode(_:)` is the only write path.
                Picker(
                    "Save as",
                    selection: Binding(
                        get: { configuration.mode },
                        set: { configuration.setMode($0) }
                    )
                ) {
                    Text("Absolute").tag(PresetMode.absolute)
                    Text("Diff").tag(PresetMode.diff)
                }
                .pickerStyle(.segmented)
            }
        }

        // MARK: - Previews

        #Preview("UserCustom · absolute") {
            Form {
                UserCustomPresetSaveModeSelectorStyle().makeBody(
                    configuration: PresetSaveModeSelectorStyleConfiguration(
                        mode: .absolute,
                        setMode: { _ in }
                    )
                )
            }
        }

        #Preview("UserCustom · diff") {
            Form {
                UserCustomPresetSaveModeSelectorStyle().makeBody(
                    configuration: PresetSaveModeSelectorStyleConfiguration(
                        mode: .diff,
                        setMode: { _ in }
                    )
                )
            }
            .preferredColorScheme(.dark)
        }

    #endif
#endif
