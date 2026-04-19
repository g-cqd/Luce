import SwiftUI

#Preview("Unauthorized (empty)") {
    // PhotoLibraryProvider reports `notDetermined` authorization in previews
    // and the carousel renders empty — that's the correct preview state and
    // avoids prompting from the preview host.
    PreviewSurface(.plain) {
        VStack(alignment: .leading, spacing: 8) {
            Text("PhotoCarousel requires Photos authorization to render live.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            PhotoCarousel(
                library: PhotoLibraryProvider(),
                activePhotoID: nil,
                editedPhotoIDs: [],
                onSelect: { _ in }
            )
            .frame(height: 100)
        }
        .padding()
    }
}
