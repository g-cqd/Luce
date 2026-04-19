import SwiftUI

#Preview("Varieties") {
    PreviewSurface(.plain) {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StatusChip("Modified", systemImage: "pencil")
                    .tint(.orange)
                StatusChip("Synced", systemImage: "checkmark")
                    .tint(.green)
                StatusChip("Error", systemImage: "exclamationmark.triangle.fill")
                    .tint(.red)
            }

            HStack {
                StatusChip("New")
                    .tint(.accentColor)
                StatusChip("Beta")
                    .tint(.purple)
                StatusChip("HDR", systemImage: "sparkles")
                    .tint(.yellow)
            }

            HStack {
                StatusChip("Exporting…", systemImage: "arrow.up.circle")
                    .tint(.blue)
            }
        }
        .padding()
    }
}

#Preview("Dark canvas") {
    PreviewSurface(.canvas) {
        HStack {
            StatusChip("HEIF HDR", systemImage: "sparkles")
                .tint(.yellow)
            StatusChip("RAW", systemImage: "camera.aperture")
                .tint(.orange)
        }
    }
}
