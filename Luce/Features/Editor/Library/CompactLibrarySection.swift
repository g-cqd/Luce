import SwiftUI

/// Hosts the `LibraryPresenter` for the drawer's inline photo
/// carousel. The presenter sits in `@State` so it survives parent
/// body recomputations while the drawer is open; the pipeline-side
/// work of switching photos stays on `EditorPresenter.selectAsset`
/// via the injected `onSelect` handler.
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
        .task { await libraryPresenter.onAppear() }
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
