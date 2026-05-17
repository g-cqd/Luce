import CoreImage
import Dependence
import Testing

@testable import Luce

@Suite("EditorPresenter Gallery Tests")
struct EditorPresenterGalleryTests {
    @MainActor
    @Test func loadImageSetsActivePhotoAndRestoresPersistedEdits() async throws {
        try await withDependencies {
            $0.photoImport = .live
        } operation: { @MainActor in
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let viewModel = EditorPresenter(photoEditStore: PhotoEditStore(url: storeURL))
            defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

            let firstID = "file:/tmp/\(UUID().uuidString)-1.png"
            let secondID = "file:/tmp/\(UUID().uuidString)-2.png"

            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: firstID)
            viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.2)
            try await Task.sleep(for: .milliseconds(800))

            await viewModel.loadImage(
                data: makePNGData(red: 0, green: 1, blue: 0), sourceIdentifier: secondID)

            #expect(viewModel.activePhotoID == secondID)

            // Reload the first image — edits should be restored from persistence
            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: firstID)
            try await Task.sleep(for: .milliseconds(100))

            #expect(viewModel.activePhotoID == firstID)
            #expect(viewModel.document.parameters.exposure == 1.2)
        }
    }

    @MainActor
    @Test func clearActivePhotoResetsEditor() async throws {
        try await withDependencies {
            $0.photoImport = .live
        } operation: { @MainActor in
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let viewModel = EditorPresenter(photoEditStore: PhotoEditStore(url: storeURL))
            defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

            let onlyID = "file:/tmp/\(UUID().uuidString).png"
            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: onlyID)

            #expect(viewModel.activePhotoID == onlyID)

            viewModel.clearActivePhoto()

            #expect(viewModel.activePhotoID == nil)
            #expect(viewModel.document.originalImage == nil)
        }
    }

    @MainActor
    @Test func editedPhotoIDsTracksModifiedPhotos() async throws {
        try await withDependencies {
            $0.photoImport = .live
        } operation: { @MainActor in
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let store = PhotoEditStore(url: storeURL)
            let viewModel = EditorPresenter(photoEditStore: store)
            defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

            let photoID = "file:/tmp/\(UUID().uuidString).png"

            await viewModel.loadImage(
                data: makePNGData(red: 1, green: 0, blue: 0), sourceIdentifier: photoID)
            viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.5)
            // Wait for debounced persistence
            try await Task.sleep(for: .milliseconds(800))

            #expect(viewModel.editedPhotoIDs.contains(photoID))
            let savedEdit = await store.edit(for: photoID)
            #expect(savedEdit != nil)
        }
    }

    private func makePNGData(red: CGFloat, green: CGFloat, blue: CGFloat) -> Data {
        let ciImage = CIImage(color: CIColor(red: red, green: green, blue: blue))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard
            let data = context.pngRepresentation(
                of: ciImage,
                format: .RGBA8,
                colorSpace: space
            )
        else {
            preconditionFailure("CIContext.pngRepresentation must succeed for solid-color test fixtures")
        }
        return data
    }
}
