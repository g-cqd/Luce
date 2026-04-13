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
final class PhotoLibraryProvider: NSObject, @preconcurrency PHPhotoLibraryChangeObserver {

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
    /// Loads a thumbnail for the given asset. Returns `nil` on failure.
    nonisolated func thumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true
            options.resizeMode = .fast

            cachingManager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                let isDegraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                if !isDegraded || image != nil {
                    continuation.resume(returning: image)
                }
            }
        }
    }
    #endif

    /// Loads full-resolution image data for editing.
    nonisolated func imageData(for asset: PHAsset) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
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
