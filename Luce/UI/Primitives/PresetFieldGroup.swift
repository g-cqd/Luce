import SwiftUI

/// Descriptor for a single row inside a `PresetFieldGroup`.
///
/// Callers
/// build an array of these once (as a static catalog) and hand them
/// to the primitive; the primitive derives per-row bindings against
/// its mask storage.
struct PresetFieldGroupEntry: Identifiable, Sendable, Equatable {
    /// Mask bits this row toggles in lockstep.
    ///
    /// Compound entries
    /// (for example White Balance = `rawTemperatureEnabled` ∪
    /// `rawTemperature` ∪ `rawTint`) carry all relevant bits so
    /// flipping the toggle updates them atomically.
    let bits: EditSnapshot.ParameterMask
    /// User-facing row label.
    let title: String
    /// Indent level (0 = top-level, 1 = subgroup entry).
    let indent: CGFloat

    var id: UInt64 { bits.rawValue }
}

/// DisclosureGroup of include/exclude toggles for a preset save sheet.
///
/// The shell owns the `Binding<EditSnapshot.ParameterMask>`; it
/// derives per-entry bindings, an "Include all" binding, and the
/// summary string ("All" / "None" / "N of M"), then hands a
/// `Configuration` to the environment's
/// `PresetFieldGroupStyle` for rendering.
struct PresetFieldGroup: View {
    let title: String
    @Binding var mask: EditSnapshot.ParameterMask
    let entries: [PresetFieldGroupEntry]

    @Environment(\.presetFieldGroupStyle) private var style

    var body: some View {
        let configuration = PresetFieldGroupStyleConfiguration(
            title: title,
            summary: summary,
            includeAll: bitBinding(for: fullMask),
            entries: entries.map { entry in
                .init(
                    id: entry.id,
                    title: entry.title,
                    indent: entry.indent,
                    isOn: bitBinding(for: entry.bits)
                )
            }
        )
        return AnyView(style.makeBody(configuration: configuration))
    }

    // MARK: - Derivations

    /// Union of every entry's bits — the "Include all" target.
    private var fullMask: EditSnapshot.ParameterMask {
        entries.reduce(EditSnapshot.ParameterMask()) { $0.union($1.bits) }
    }

    private var summary: String {
        let total = entries.count
        guard total > 0 else { return "None" }
        let included = entries.filter { mask.isSuperset(of: $0.bits) }.count
        if included == 0 { return "None" }
        if included == total { return "All" }
        return "\(included) of \(total)"
    }

    private func bitBinding(for bits: EditSnapshot.ParameterMask) -> Binding<Bool> {
        Binding(
            get: { mask.isSuperset(of: bits) },
            set: { isOn in
                if isOn {
                    mask.formUnion(bits)
                } else {
                    mask.subtract(bits)
                }
            }
        )
    }
}

#Preview("PresetFieldGroup · light partial") {
    @Previewable @State var mask: EditSnapshot.ParameterMask = [.exposure, .contrast]
    Form {
        Section {
            PresetFieldGroup(
                title: "Light",
                mask: $mask,
                entries: [
                    .init(bits: .exposure, title: "Exposure", indent: 0),
                    .init(bits: .contrast, title: "Contrast", indent: 0),
                    .init(bits: .brightness, title: "Brightness", indent: 0),
                    .init(bits: .highlights, title: "Highlights", indent: 0),
                    .init(bits: .shadows, title: "Shadows", indent: 0),
                ]
            )
        }
    }
}
