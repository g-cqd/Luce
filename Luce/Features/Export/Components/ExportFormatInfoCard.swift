import SwiftUI

/// Informational `Form` section summarizing the current format's capabilities.
///
/// Pure function of the supplied `FormatCapabilities`. No state, no bindings —
/// safe to recompute cheaply on every `body` invalidation.
struct ExportFormatInfoCard: View {

    let capabilities: FormatCapabilities

    var body: some View {
        Section("Format Information") {
            Text(capabilities.settingsSummary)
                .font(.footnote)
                .foregroundStyle(.secondary)
            LabeledContent("Compression", value: capabilities.compressionDescription)
            LabeledContent("Max Resolution", value: capabilities.maxResolution)
            LabeledContent("Alpha", value: capabilities.alphaDescription)
            LabeledContent("Quality", value: capabilities.qualityDescription)
        }
    }
}
