import SwiftUI

/// `Form` section hosting the preserve-metadata toggle.
///
/// Gated on `ExportSettings.isMetadataPreservationAvailable`, which folds in
/// both the per-format capability and HEIF's HDR state — so the whole section
/// (header included) collapses when metadata can't be honored (AVIF, DNG
/// sidecar, or HDR HEIF) rather than showing a dead control.
struct ExportMetadataControls: View {
    @Binding var settings: ExportSettings

    var body: some View {
        if settings.isMetadataPreservationAvailable {
            Section("Metadata") {
                Toggle("Preserve Metadata", isOn: $settings.preserveMetadata)
            }
        }
    }
}
