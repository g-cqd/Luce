import SwiftUI

/// `Form` section rendering the live export preview (or a placeholder while
/// the pipeline is still producing the first image).
///
/// The section uses `listRowInsets` / `listRowBackground(.clear)` so the
/// preview appears flush inside the form without the usual cell chrome.
struct ExportPreviewSurface: View {

    let previewImage: CGImage?

    var body: some View {
        Section {
            Group {
                if let preview = previewImage {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel("Export preview")
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.secondary.opacity(0.15))
                        .frame(height: 160)
                        .overlay { ProgressView() }
                        .accessibilityLabel("Preparing export preview")
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            .listRowBackground(Color.clear)
        }
    }
}
