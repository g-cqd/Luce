import SwiftUI

/// `Form` section hosting the preserve-metadata toggle.
///
/// Gated on `ExportFormat.supportsMetadataPreservation` — if the current
/// format doesn't support metadata preservation the section body is empty.
struct ExportMetadataControls: View {

    @Binding var settings: ExportSettings

    var body: some View {
        Section("Metadata") {
            if settings.format.supportsMetadataPreservation {
                Toggle("Preserve Metadata", isOn: $settings.preserveMetadata)
            }
        }
    }
}
