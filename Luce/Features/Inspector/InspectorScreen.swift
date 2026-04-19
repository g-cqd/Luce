import Photos
import SwiftUI

/// Host for the editor's right-hand (or bottom-drawer) adjustment column.
///
/// Chooses between two layouts based on the ambient horizontal size class:
/// - **Compact**: `ScrollView { AdjustmentPanel }` only. The compact library
///   is presented as a separate shelf in `EditorView`, and the metadata lives
///   behind the Photo Info toolbar action.
/// - **Regular**: a scrollable column with an expandable Library carousel, the
///   `AdjustmentPanel`, a divider, and the full `PhotoMetadataList`.
struct InspectorScreen: View {
    let viewModel: EditorViewModel

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var showLibrary = false

    private var isCompact: Bool { hSizeClass == .compact }

    var body: some View {
        if isCompact {
            compactLayout
        } else {
            regularLayout
        }
    }

    /// Compact (bottom/side drawer): no metadata — accessible via Photo Info button.
    /// The library is hosted as a separate shelf in `EditorView` for compact layouts,
    /// so it doesn't appear in this scroll content.
    private var compactLayout: some View {
        ScrollView {
            VStack(spacing: 0) {
                AdjustmentPanel(adjustments: viewModel.adjustments)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    /// Regular (inspector sidebar): full scrollable panel with metadata.
    private var regularLayout: some View {
        ScrollView {
            VStack(spacing: 24) {
                libraryRow
                    .padding(.top, 12)

                AdjustmentPanel(adjustments: viewModel.adjustments)

                Divider()
                    .padding(.horizontal)

                PhotoMetadataList(asset: viewModel.document.asset)
                    .padding(.horizontal)
                    .padding(.bottom, 20)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    @ViewBuilder
    private var libraryRow: some View {
        if viewModel.library.assets.count > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLibrary.toggle()
                    }
                } label: {
                    HStack {
                        Text("Library")
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showLibrary ? 90 : 0))
                    }
                }
                .buttonStyle(.plain)

                if showLibrary {
                    PhotoCarousel(
                        library: viewModel.library,
                        activePhotoID: viewModel.activePhotoID,
                        editedPhotoIDs: viewModel.editedPhotoIDs,
                        onSelect: { asset in
                            Task { await viewModel.selectAsset(asset) }
                        }
                    )
                }
            }
            .padding(.horizontal)
        }
    }
}
