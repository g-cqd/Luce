import CoreImage
import Testing

@testable import Prometheus

@Suite("EditorViewModel Gallery Tests")
struct EditorViewModelGalleryTests {
    @MainActor
    @Test func galleryRetainsLoadedPhotosAndRestoresPersistedEdits() async throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
        let viewModel = EditorViewModel(photoEditStore: PhotoEditStore(url: storeURL))
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        let firstID = "file:/tmp/\(UUID().uuidString)-1.png"
        let secondID = "file:/tmp/\(UUID().uuidString)-2.png"

        await viewModel.loadImage(data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: firstID)
        viewModel.updateRenderedParameter(\.exposure, to: 1.2)
        try await Task.sleep(for: .milliseconds(800))

        await viewModel.loadImage(data: makePNGData(red: 0, green: 1, blue: 0), sourceIdentifier: secondID)

        #expect(viewModel.galleryItems.count == 2)
        #expect(viewModel.activePhotoID == secondID)

        await viewModel.selectPhoto(firstID)
        try await Task.sleep(for: .milliseconds(100))

        #expect(viewModel.activePhotoID == firstID)
        #expect(viewModel.document.parameters.exposure == 1.2)
    }

    @MainActor
    @Test func removeGalleryItemSwitchesToNextPhoto() async throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
        let viewModel = EditorViewModel(photoEditStore: PhotoEditStore(url: storeURL))
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        let firstID = "file:/tmp/\(UUID().uuidString)-1.png"
        let secondID = "file:/tmp/\(UUID().uuidString)-2.png"

        await viewModel.loadImage(data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: firstID)
        await viewModel.loadImage(data: makePNGData(red: 0, green: 1, blue: 0), sourceIdentifier: secondID)

        #expect(viewModel.galleryItems.count == 2)
        #expect(viewModel.activePhotoID == secondID)

        await viewModel.removeGalleryItem(secondID)

        #expect(viewModel.galleryItems.count == 1)
        #expect(viewModel.activePhotoID == firstID)
    }

    @MainActor
    @Test func removeLastGalleryItemClearsEditor() async throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
        let viewModel = EditorViewModel(photoEditStore: PhotoEditStore(url: storeURL))
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        let onlyID = "file:/tmp/\(UUID().uuidString).png"
        await viewModel.loadImage(data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: onlyID)

        #expect(viewModel.galleryItems.count == 1)

        await viewModel.removeGalleryItem(onlyID)

        #expect(viewModel.galleryItems.isEmpty)
        #expect(viewModel.activePhotoID == nil)
        #expect(viewModel.document.originalImage == nil)
    }

    @MainActor
    @Test func removeGalleryItemCleansBadgeAndPersistedEdit() async throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
        let store = PhotoEditStore(url: storeURL)
        let viewModel = EditorViewModel(photoEditStore: store)
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        let photoID = "file:/tmp/\(UUID().uuidString).png"

        await viewModel.loadImage(data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: photoID)
        viewModel.updateRenderedParameter(\.exposure, to: 1.5)
        // Wait for debounced persistence
        try await Task.sleep(for: .milliseconds(800))

        #expect(viewModel.editedPhotoIDs.contains(photoID))
        let savedEdit = await store.edit(for: photoID)
        #expect(savedEdit != nil)

        await viewModel.removeGalleryItem(photoID)

        #expect(!viewModel.editedPhotoIDs.contains(photoID))
        let deletedEdit = await store.edit(for: photoID)
        #expect(deletedEdit == nil)
    }

    private func makePNGData(red: CGFloat, green: CGFloat, blue: CGFloat) -> Data {
        let ciImage = CIImage(color: CIColor(red: red, green: green, blue: blue))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        return context.pngRepresentation(
            of: ciImage,
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
        )!
    }
}
