import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      PresetSaveModeSelector
// Path:           Luce/UI/Primitives/PresetSaveModeSelector.swift
// Style kind:     control (mode picker in save-preset flow)
// Configuration semantic fields:
//   - mode: PresetMode (.absolute | .diff)
//   - setMode: (PresetMode) -> Void
// Env reads needed in styles:
//   (none by default; designers may read \.designTokens for spacing)
// Accessibility contract (shell-owned):
//   - Each mode option is labeled by its user-facing name; the footer
//     text reads as the picker's description. No custom traits.
// Tokens used in default style:
//   - picker style    → .inline (iOS settings convention)
//   - footer          → automatic caption via Form
// Invariants not to move into styles:
//   - `PresetMode` is the canonical source of truth; styles must not
//     invent new modes or stash extra state here.
//   - The picker MUST call `setMode` with the selected mode; it is
//     the shell's only write path back to the bound value.
// Variants to author (Phase 5):
//   - .radioCards   # USER: two large cards with icon + title + copy
//   - .segmented    # USER: segmented control; footer below
//   - .menu         # USER: single-line Menu trigger for compact UI
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - Modes: [.absolute, .diff]
// ─────────────────────────────────────────────────────────────────────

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
