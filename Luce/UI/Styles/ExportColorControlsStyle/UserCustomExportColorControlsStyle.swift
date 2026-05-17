import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ExportColorControls
// Path:           Luce/Features/Export/Components/ExportColorControls.swift
// Style kind:     behavioral (capability-gated picker + toggle / fallback)
// Configuration semantic fields:
//   - colorSpace: Binding<ExportColorSpace>
//   - embedColorProfile: Binding<Bool>
//   - colorSpaces: [ExportColorSpace]
//   - supportsColorSpaceSelection: Bool
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Color Space" / "Embed Color Profile"
//   - value: selected space / toggle state
//   - traits: .isButton / .toggle
// Tokens used in default style (before/after):
//   - (none — pure semantic Section + Picker/Toggle/LabeledContent)
// Invariants not to move into styles:
//   - Shell decides which branch to render via supportsColorSpaceSelection.
//   - RAW-preserving formats (e.g. DNG) MUST render the fallback row —
//     styles can restyle the fallback but must not hide it.
// Variants to author (Phase 5):
//   - .segmentedWithSwatch   # USER: space chip + swatch
//   - .rawInfoCard           # USER: tinted info card for RAW fallback
//   - .plainLanguage         # USER: descriptive caption under toggle
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [picker-srgb, picker-p3, raw-fallback]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ExportColorControls` variant.
///
/// # USER: craft your design here
///
/// Ideas: a segmented color-space picker with a preview swatch,
/// a plain-language explanation below the embed toggle, icon
/// accessories next to each color-space tag, or a card-style
/// fallback for RAW formats with a subtle tinted background. Stay
/// in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomExportColorControlsStyle: ExportColorControlsStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Section("Color") {
                if configuration.supportsColorSpaceSelection {
                    Picker("Color Space", selection: configuration.colorSpace) {
                        ForEach(configuration.colorSpaces) { space in
                            Text(space.displayName).tag(space)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Embed Color Profile", isOn: configuration.embedColorProfile)
                        .tint(tokens.colors.accent)
                } else {
                    HStack(spacing: tokens.spacing.s) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(tokens.colors.textSecondary)
                        Text("Uses original RAW color data")
                            .font(.footnote)
                            .foregroundStyle(tokens.colors.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Previews

    private struct _UserCustomExportColorPreviewHost: View {
        @State var colorSpace: ExportColorSpace = .sRGB
        @State var embed: Bool = true
        let supportsColorSpaceSelection: Bool
        var body: some View {
            Form {
                UserCustomExportColorControlsStyle().makeBody(
                    configuration: ExportColorControlsStyleConfiguration(
                        colorSpace: $colorSpace,
                        embedColorProfile: $embed,
                        colorSpaces: ExportColorSpace.allCases,
                        supportsColorSpaceSelection: supportsColorSpaceSelection
                    ))
            }
        }
    }

    #Preview("UserCustom · picker") {
        _UserCustomExportColorPreviewHost(supportsColorSpaceSelection: true)
    }

    #Preview("UserCustom · RAW fallback") {
        _UserCustomExportColorPreviewHost(supportsColorSpaceSelection: false)
    }

    #Preview("UserCustom · dark") {
        _UserCustomExportColorPreviewHost(supportsColorSpaceSelection: true)
            .preferredColorScheme(.dark)
    }

#endif
