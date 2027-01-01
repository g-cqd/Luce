#if DEBUG
    import SwiftUI

    #Preview("Placeholder — no image yet") {
        PreviewSurface(.form) {
            Form {
                ExportPreviewSurface(previewImage: nil)
            }
        }
    }

    #Preview("With image") {
        PreviewSurface(.form) {
            Form {
                ExportPreviewSurface(previewImage: makePreviewImage())
            }
        }
    }

    // MARK: - Fixtures

    /// Builds a tiny 32x32 gradient CGImage so the preview surface has something
    /// non-nil to render without pulling in real assets or touching disk.
    private func makePreviewImage() -> CGImage? {
        let width = 32
        let height = 32
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }

        let colors =
            [
                CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1),
                CGColor(red: 0.9, green: 0.3, blue: 0.5, alpha: 1),
            ] as CFArray
        guard
            let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: colors,
                locations: [0, 1]
            )
        else { return nil }
        ctx.drawLinearGradient(
            gradient,
            start: .zero,
            end: CGPoint(x: width, y: height),
            options: []
        )
        return ctx.makeImage()
    }
#endif
