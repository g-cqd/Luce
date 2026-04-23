import SwiftUI

/// Baseline `PresetFieldGroup` visual — a `DisclosureGroup` whose label
/// combines the group's title with a right-aligned summary badge
/// ("All" / "None" / "N of M"), and whose body is a leading
/// "Include all" toggle followed by the individual entry toggles.
///
/// Designers overriding this style can retheme the summary badge,
/// reshape the disclosure chevron, or reorganize indent without
/// touching the shell — the shell guarantees the bindings stay valid
/// and the summary string stays synchronized with the bitmask.
struct DefaultPresetFieldGroupStyle: PresetFieldGroupStyle {

    func makeBody(configuration: Configuration) -> some View {
        DisclosureGroup {
            Toggle("Include all", isOn: configuration.includeAll)
                .fontWeight(.semibold)
            ForEach(configuration.entries) { entry in
                Toggle(entry.title, isOn: entry.isOn)
                    .padding(.leading, entry.indent * 16)
            }
        } label: {
            HStack {
                Text(configuration.title)
                    .fontWeight(.medium)
                Spacer()
                Text(configuration.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview("PresetFieldGroup · partial") {
    @Previewable @State var light = true
    @Previewable @State var dark = false
    Form {
        Section {
            DefaultPresetFieldGroupStyle().makeBody(
                configuration: PresetFieldGroupStyleConfiguration(
                    title: "Light",
                    summary: "1 of 2",
                    includeAll: .constant(false),
                    entries: [
                        .init(id: 1, title: "Exposure",   indent: 0, isOn: .constant(true)),
                        .init(id: 2, title: "Brightness", indent: 0, isOn: .constant(false)),
                    ]
                )
            )
        }
    }
}

#Preview("PresetFieldGroup · all") {
    Form {
        Section {
            DefaultPresetFieldGroupStyle().makeBody(
                configuration: PresetFieldGroupStyleConfiguration(
                    title: "Color",
                    summary: "All",
                    includeAll: .constant(true),
                    entries: [
                        .init(id: 1, title: "Temperature", indent: 0, isOn: .constant(true)),
                        .init(id: 2, title: "Tint",        indent: 0, isOn: .constant(true)),
                    ]
                )
            )
        }
    }
    .preferredColorScheme(.dark)
}
