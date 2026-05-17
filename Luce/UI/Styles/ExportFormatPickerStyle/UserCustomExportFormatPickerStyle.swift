import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ExportFormatPicker
// Path:           Luce/Features/Export/Components/ExportFormatPicker.swift
// Style kind:     behavioral
// Configuration semantic fields:
//   - selection: Binding<ExportFormat>
//   - formats: [ExportFormat]
//   - onChange: (ExportFormat) -> Void  (presenter reconciles dependents)
// Env reads needed in styles:
//   (none — relies on ambient Form chrome)
// Accessibility contract (shell-owned):
//   - label: "Format" (Picker label)
//   - value: selected format's displayName
//   - traits: .isButton / menu affordance
// Tokens used in default style (before/after):
//   - (none — pure semantic Section + Picker)
// Invariants not to move into styles:
//   - onChange MUST fire after user-driven selection so the presenter
//     can reconcile dependent settings (quality, bit depth, color
//     space). Styles must preserve the .onChange wiring verbatim.
// Variants to author (Phase 5):
//   - .segmented     # USER: segmented control
//   - .cardGrid      # USER: wrap-grid of format cards
//   - .chipRow       # USER: horizontally scrolling chips
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [jpeg-selected, heic-selected, dng-selected]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ExportFormatPicker` variant.
///
/// # USER: craft your design here
///
/// Ideas: a segmented control (`.pickerStyle(.segmented)`) when format
/// count is small, a wrap-grid of labeled cards (icon + format name),
/// a horizontally scrolling chip row, or an accent-tinted menu button.
/// Stay in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomExportFormatPickerStyle: ExportFormatPickerStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Section("Format") {
                Picker("Format", selection: configuration.selection) {
                    ForEach(configuration.formats) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: configuration.selection.wrappedValue) { _, newFormat in
                    configuration.onChange(newFormat)
                }
            }
        }
    }

    // MARK: - Previews

    private struct _UserCustomExportFormatPickerPreviewHost: View {
        @State var selection: ExportFormat = .jpeg
        var body: some View {
            Form {
                UserCustomExportFormatPickerStyle().makeBody(
                    configuration: ExportFormatPickerStyleConfiguration(
                        selection: $selection,
                        formats: ExportFormat.allCases,
                        onChange: { _ in }
                    ))
            }
        }
    }

    #Preview("UserCustom · light") {
        _UserCustomExportFormatPickerPreviewHost()
    }

    #Preview("UserCustom · dark") {
        _UserCustomExportFormatPickerPreviewHost()
            .preferredColorScheme(.dark)
    }

#endif
