import SwiftUI

/// Inline `Picker` with a per-mode explanatory footer, rendered inside
/// a `Form.Section` so the footer copy sits naturally beneath the
/// picker — matching iOS native settings conventions.
struct DefaultPresetSaveModeSelectorStyle: PresetSaveModeSelectorStyle {
    func makeBody(configuration: Configuration) -> some View {
        Section {
            Picker(
                "Save as",
                selection: Binding(
                    get: { configuration.mode },
                    set: { configuration.setMode($0) }
                )
            ) {
                Text("Absolute values").tag(PresetMode.absolute)
                Text("Difference from source").tag(PresetMode.diff)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Mode")
        } footer: {
            Text(footerCopy(for: configuration.mode))
        }
    }

    private func footerCopy(for mode: PresetMode) -> String {
        switch mode {
            case .absolute:
                "Applies the exact values you set, regardless of the target photo."
            case .diff:
                "Applies the delta between these values and the source photo's baseline — so '+200 K warmer' carries across photos with different white balances."
        }
    }
}

#Preview("PresetSaveModeSelector · absolute") {
    Form {
        DefaultPresetSaveModeSelectorStyle().makeBody(
            configuration: PresetSaveModeSelectorStyleConfiguration(
                mode: .absolute,
                setMode: { _ in }
            )
        )
    }
}

#Preview("PresetSaveModeSelector · diff") {
    Form {
        DefaultPresetSaveModeSelectorStyle().makeBody(
            configuration: PresetSaveModeSelectorStyleConfiguration(
                mode: .diff,
                setMode: { _ in }
            )
        )
    }
    .preferredColorScheme(.dark)
}
