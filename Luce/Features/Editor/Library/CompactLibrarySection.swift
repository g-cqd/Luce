import SwiftUI

/// Hosts the `LibraryPresenter` for the drawer's inline photo carousel.
///
/// The presenter is stored in `@State` so it survives the parent's body
/// recomputations while the drawer is open. It delegates asset loading
/// back to the editor presenter via the injected `onSelect` handler —
/// the pipeline-side work of switching photos still lives on
/// `EditorPresenter.selectAsset`.
struct CompactLibrarySection: View {

    @Bindable var presenter: EditorPresenter
    @State private var libraryPresenter: LibraryPresenter

    init(presenter: EditorPresenter) {
        self.presenter = presenter
        self._libraryPresenter = State(
            wrappedValue: Self.makePresenter(presenter: presenter)
        )
    }

    var body: some View {
        PhotoCarousel(
            library: libraryPresenter.library,
            activePhotoID: presenter.activePhotoID,
            editedPhotoIDs: presenter.editedPhotoIDs,
            onSelect: { asset in
                Task { await libraryPresenter.onSelectAsset(asset) }
            }
        )
    }

    private static func makePresenter(presenter: EditorPresenter) -> LibraryPresenter {
        LibraryPresenter(
            library: presenter.library,
            onSelect: { [weak presenter] asset in
                await presenter?.selectAsset(asset)
            }
        )
    }
}
