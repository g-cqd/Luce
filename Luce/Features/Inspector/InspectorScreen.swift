import Photos
import SwiftUI

/// Host for the editor's right-hand (or bottom-drawer) adjustment column.
///
/// Chooses between two layouts based on the ambient horizontal size class:
/// - **Compact**: `ScrollView { AdjustmentPanel }` only. The compact library
///   is presented as a separate shelf in `EditorView`, and the metadata lives
///   behind the Photo Info toolbar action.
/// - **Regular**: a scrollable column with an expandable Library carousel, the
///   `AdjustmentPanel`, and the standalone `PhotoMetadataSection` block.
struct InspectorScreen: View {
    let presenter: EditorPresenter

    @Environment(\.horizontalSizeClass) private var hSizeClass
    /// Points the host drawer is translated below the visible region.
    /// When the compact panel sits inside a `BottomDrawerContainer`
    /// below the highest detent, the scroll viewport extends past the
    /// drawer; reserving this as bottom content margin lets the last
    /// item scroll into view. `0` outside a drawer.
    @Environment(\.drawerBottomScrollPadding) private var drawerBottomScrollPadding
    @State private var showLibrary = false

    private var isCompact: Bool { hSizeClass == .compact }

    var body: some View {
        if isCompact {
            compactLayout
        } else {
            regularLayout
        }
    }

    /// Compact (bottom/side drawer): no metadata — surfaced via the
    /// Photo Info button. The library is hosted as a separate shelf in
    /// `EditorScreen`, not inside this scroll content.
    ///
    /// Layer management is NOT inline here: it lives in the mutually-exclusive
    /// `LayerSheetContent` reached from the action bar's "Layers" affordance, so
    /// this panel shows only the focused layer's adjustment controls (which lock
    /// when that layer is turned off).
    private var compactLayout: some View {
        ScrollView {
            AdjustmentPanel(adjustments: presenter.adjustments)
        }
        // Reserve the off-screen drawer slack at the bottom so the
        // last adjustment row can scroll into view below the highest
        // detent. No-op at the highest detent (value is 0).
        .contentMargins(.bottom, drawerBottomScrollPadding, for: .scrollContent)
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

                // Layer management lives in the mutually-exclusive Layers sheet
                // (action-bar affordance), not inline — this column edits the
                // focused layer only.
                AdjustmentPanel(adjustments: presenter.adjustments)

                PhotoMetadataSection(
                    model: PhotoMetadataSectionModel(asset: presenter.document.asset)
                )
            }
        }
        #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
        #endif
    }

    @ViewBuilder
    private var libraryRow: some View {
        if presenter.library.assets.count > 0 {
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
                        library: presenter.library,
                        activePhotoID: presenter.activePhotoID,
                        editedPhotoIDs: presenter.editedPhotoIDs,
                        onSelect: { asset in
                            Task { await presenter.selectAsset(asset) }
                        }
                    )
                }
            }
            .padding(.horizontal)
        }
    }
}
