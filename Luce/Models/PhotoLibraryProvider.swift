import Photos

#if canImport(UIKit)
    import UIKit
#endif

/// Provides access to the device photo library via PhotoKit.
///
/// Fetches all image assets sorted by creation date (newest first),
/// serves thumbnails through `PHCachingImageManager`, and observes
/// library changes to keep the fetch result current.
@MainActor
@Observable
final class PhotoLibraryProvider: NSObject, PHPhotoLibraryChangeObserver {
    // MARK: - Public State

    private(set) var assets: PHFetchResult<PHAsset> = .init()
    private(set) var authorizationStatus: PHAuthorizationStatus = .notDetermined

    // MARK: - Private

    private let cachingManager = PHCachingImageManager()
    private let fetchOptions: PHFetchOptions = {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        return options
    }()

    // MARK: - Init

    override init() {
        super.init()
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    // MARK: - Authorization

    func requestAccessIfNeeded() async {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .authorized || current == .limited {
            authorizationStatus = current
            fetchAssets()
            PHPhotoLibrary.shared().register(self)
            return
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status

        if status == .authorized || status == .limited {
            fetchAssets()
            PHPhotoLibrary.shared().register(self)
        }
    }

    // MARK: - Fetching

    private func fetchAssets() {
        assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)
    }

    // MARK: - Thumbnail Loading

    #if canImport(UIKit)
        /// Loads a thumbnail for the given asset.
        ///
        /// Returns `nil` on failure.
        nonisolated func thumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
            await withCheckedContinuation { continuation in
                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = true
                options.resizeMode = .fast
                options.isSynchronous = false

                cachingManager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFill,
                    options: options
                ) { image, _ in
                    continuation.resume(returning: image)
                }
            }
        }
    #endif

    /// Loads full-resolution original image data for editing.
    ///
    /// Prefers the RAW resource (DNG, CR2, etc.) when available so that
    /// `RAWProcessor` and ProRAW detection work correctly. Falls back to
    /// `requestImageDataAndOrientation(.original)` for non-RAW assets.
    nonisolated func imageData(for asset: PHAsset) async throws -> Data {
        // Check for a RAW resource first — PHAssetResource gives us the
        // actual file bytes, not a processed representation.
        let resources = PHAssetResource.assetResources(for: asset)
        let rawUTIs: Set<String> = [
            "com.adobe.raw-image",  // DNG
            "com.canon.cr2-raw-image",
            "com.canon.cr3-raw-image",
            "com.nikon.raw-image",  // NEF
            "com.sony.raw-image",  // ARW
            "com.olympus.raw-image",  // ORF
            "com.fuji.raw-image",  // RAF
            "com.panasonic.raw-image",  // RW2
        ]

        let rawResource = resources.first { resource in
            rawUTIs.contains(resource.uniformTypeIdentifier)
        }

        if let rawResource {
            return try await loadResourceData(rawResource)
        }

        // Fallback: request original (unedited) image data via PHImageManager.
        return try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.version = .original
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                } else if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: PhotoLibraryError.failedToLoadImageData)
                }
            }
        }
    }

    /// Loads raw bytes from a specific PHAssetResource.
    private nonisolated func loadResourceData(_ resource: PHAssetResource) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            var buffer = Data()
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true

            PHAssetResourceManager.default().requestData(
                for: resource,
                options: options,
                dataReceivedHandler: { chunk in
                    buffer.append(chunk)
                },
                completionHandler: { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: buffer)
                    }
                }
            )
        }
    }

    // MARK: - Change Observer

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let changes = changeInstance.changeDetails(for: self.assets) else { return }
            self.assets = changes.fetchResultAfterChanges
        }
    }
}

// MARK: - Errors

enum PhotoLibraryError: LocalizedError {
    case failedToLoadImageData

    var errorDescription: String? {
        switch self {
            case .failedToLoadImageData:
                return "Failed to load image data from the photo library."
        }
    }
}
