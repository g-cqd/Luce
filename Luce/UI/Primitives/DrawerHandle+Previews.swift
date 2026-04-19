import SwiftUI

#Preview("Horizontal — bottom drawer") {
    PreviewSurface(.canvas, padding: 0) {
        VStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(white: 0.08))
                    .frame(height: 220)
                DrawerHandle(orientation: .horizontal)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 12)
        }
    }
}

#Preview("Vertical — side drawer") {
    PreviewSurface(.canvas, padding: 0) {
        HStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(white: 0.08))
                    .frame(width: 280)
                DrawerHandle(orientation: .vertical)
                    .padding(.leading, 4)
            }
            .padding(.vertical, 40)
        }
    }
}

#Preview("Bright variant") {
    PreviewSurface(.canvas) {
        DrawerHandle(orientation: .horizontal, opacity: 0.8)
            .background(Color(white: 0.12))
    }
}
