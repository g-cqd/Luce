#if DEBUG
    import Foundation

    /// Reusable `PhotoAsset` / metadata fixtures for previews and tests.
    enum AssetFixtures {
        /// Fully populated asset — rich EXIF, RAW + HDR capabilities enabled.
        /// Use this to exercise every row in `PhotoMetadataList`.
        static let richRAW: PhotoAsset = {
            var meta = ImageMetadata()
            meta.cameraModel = "iPhone 15 Pro"
            meta.lensModel = "iPhone 15 Pro back camera 6.765mm f/1.78"
            meta.iso = 200
            meta.focalLength = 24
            meta.exposureCompensation = -0.3
            meta.whiteBalanceKelvin = 5600
            meta.hasHDRData = true

            var caps = PhotoCapabilities()
            caps.hasRAWSource = true
            caps.isProRAW = true
            caps.supportsHDRAdjustments = true
            caps.supportsLensCorrection = true
            caps.supportsHighlightRecovery = true

            return PhotoAsset(
                persistentID: "fixture-rich-raw",
                metadata: meta,
                dimensions: PhotoAsset.Dimensions(width: 4032, height: 3024),
                colorSpaceName: "Display P3",
                capabilities: caps
            )
        }()

        /// Minimal asset — no EXIF, no RAW, no HDR. Exercises the "Unknown" /
        /// "Unavailable" rendering path.
        static let minimalJPEG: PhotoAsset = PhotoAsset(
            persistentID: "fixture-minimal-jpeg",
            metadata: ImageMetadata(),
            dimensions: PhotoAsset.Dimensions(width: 1200, height: 900),
            colorSpaceName: "sRGB",
            capabilities: PhotoCapabilities()
        )
    }
#endif
