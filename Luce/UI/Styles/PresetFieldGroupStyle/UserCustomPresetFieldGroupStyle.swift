#if DEBUG
    import SwiftUI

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
#endif
