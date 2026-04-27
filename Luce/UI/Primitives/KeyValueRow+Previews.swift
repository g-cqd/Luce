import SwiftUI

#Preview("Camera metadata") {
    PreviewSurface(.form) {
        VStack(spacing: 0) {
            KeyValueRow("Camera", value: "Apple iPhone 15 Pro")
            Divider()
            KeyValueRow("Lens", value: "Main Camera — 24 mm f/1.78")
            Divider()
            KeyValueRow("ISO", value: "100")
            Divider()
            KeyValueRow("Shutter", value: "1/250 s")
            Divider()
            KeyValueRow("Aperture", value: "f/1.78")
            Divider()
            KeyValueRow("Focal length", value: "24 mm")
            Divider()
            KeyValueRow("Focus", value: nil)  // placeholder — unknown
        }
        .padding()
    }
}

#Preview("Truncating value") {
    PreviewSurface(.form) {
        KeyValueRow(
            "File",
            value:
                "2026-04-19_17-32-04_IMG_a-really-long-name-that-should-truncate-in-the-middle.DNG"
        )
        .padding()
    }
}

#Preview("Placeholder dashes") {
    PreviewSurface(.form) {
        VStack(spacing: 0) {
            KeyValueRow("Camera", value: nil)
            Divider()
            KeyValueRow("Lens", value: nil)
            Divider()
            KeyValueRow("ISO", value: nil)
        }
        .padding()
    }
}
