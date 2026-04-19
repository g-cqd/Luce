import SwiftUI

#Preview("JPEG") {
    PreviewSurface(.form) {
        Form {
            ExportFormatInfoCard(
                capabilities: FormatCapabilities.capabilities(for: .jpeg)
            )
        }
    }
}

#Preview("PNG") {
    PreviewSurface(.form) {
        Form {
            ExportFormatInfoCard(
                capabilities: FormatCapabilities.capabilities(for: .png)
            )
        }
    }
}

#Preview("DNG sidecar") {
    PreviewSurface(.form) {
        Form {
            ExportFormatInfoCard(
                capabilities: FormatCapabilities.capabilities(for: .dngSidecar)
            )
        }
    }
}
