import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      PresetFieldGroup
// Path:           Luce/UI/Primitives/PresetFieldGroup.swift
// Style kind:     control (group of include/exclude toggles)
// Configuration semantic fields:
//   - title: String                                  (group name)
//   - summary: String                                ("All" / "None" / "N of M")
//   - includeAll: Binding<Bool>                      (master toggle)
//   - entries: [Entry]
//       - id: UInt64
//       - title: String
//       - indent: CGFloat                            (0 = top, 1 = subgroup)
//       - isOn: Binding<Bool>
// Env reads needed in styles:
//   (none by default; designers may read \.designTokens for spacing)
// Accessibility contract (shell-owned):
//   - Each row toggle is labeled by its entry title.
//   - The "Include all" toggle must be navigable before the entry rows.
//   - The summary string is decorative — omit from traits or expose as
//     an accessibility value on the disclosure label.
// Tokens used in default style:
//   - DisclosureGroup chrome
//   - summary font              → .caption / .secondary
//   - include-all row           → .semibold
//   - entry indent              → 16 pt per level
// Invariants not to move into styles:
//   - `includeAll` and every `isOn` binding must be driven by the
//     shell's mask storage; styles must not store toggle state.
//   - Entry order is fixed by the shell — do not reorder in makeBody.
// Variants to author (Phase 5):
//   - .compactChecklist    # USER: dense checklist without disclosure
//   - .cardsWithIcons      # USER: card rows with leading SF Symbols
//   - .groupedBadges       # USER: swap summary Text for a capsule badge
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - State: [empty, partial, full]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `PresetFieldGroup` variant.
///
/// Copy `makeBody` from `DefaultPresetFieldGroupStyle` as a starting
/// point, then diverge — swap the DisclosureGroup for a cards list,
/// restyle the summary badge, or restyle the include-all row.
///
/// # USER: craft your design here

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomPresetFieldGroupStyle: PresetFieldGroupStyle {
        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here. The shell owns every binding —
            // styles must forward writes through `configuration.*.isOn` and
            // `configuration.includeAll` as-is.
            DisclosureGroup(configuration.title) {
                Toggle("Include all", isOn: configuration.includeAll)
                ForEach(configuration.entries) { entry in
                    Toggle(entry.title, isOn: entry.isOn)
                        .padding(.leading, entry.indent * 12)
                }
            }
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · partial") {
        @Previewable @State var light = true
        @Previewable @State var dark = false
        Form {
            Section {
                UserCustomPresetFieldGroupStyle().makeBody(
                    configuration: PresetFieldGroupStyleConfiguration(
                        title: "Light",
                        summary: "1 of 2",
                        includeAll: .constant(false),
                        entries: [
                            .init(id: 1, title: "Exposure", indent: 0, isOn: .constant(true)),
                            .init(id: 2, title: "Brightness", indent: 0, isOn: .constant(false)),
                        ]
                    )
                )
            }
        }
    }

    #Preview("UserCustom · all") {
        Form {
            Section {
                UserCustomPresetFieldGroupStyle().makeBody(
                    configuration: PresetFieldGroupStyleConfiguration(
                        title: "Color",
                        summary: "All",
                        includeAll: .constant(true),
                        entries: [
                            .init(id: 1, title: "Temperature", indent: 0, isOn: .constant(true)),
                            .init(id: 2, title: "Tint", indent: 0, isOn: .constant(true)),
                        ]
                    )
                )
            }
        }
        .preferredColorScheme(.dark)
    }

#endif
