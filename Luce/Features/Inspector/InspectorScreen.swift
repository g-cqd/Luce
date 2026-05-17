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
    ///
    /// When
    /// the compact panel sits inside a `BottomDrawerContainer` at a detent
    /// other than the highest, the scroll viewport extends below the
    /// on-screen drawer; reserving this as bottom content margin lets the
    /// last item scroll up into the visible region. Outside a drawer the
    /// value is `0` and behavior is unchanged.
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

    /// Compact (bottom/side drawer): no metadata — accessible via Photo Info button.
    ///
    /// The library is hosted as a separate shelf in `EditorView` for compact layouts,
    /// so it doesn't appear in this scroll content.
    private var compactLayout: some View {
        ScrollView {
            VStack(spacing: 0) {
                AdjustmentPanel(adjustments: presenter.adjustments)
            }
        }
        // Reserve the off-screen drawer slack at the bottom of the scroll
        // content so the last adjustment row can scroll up into the visible
        // region when the drawer is below its highest detent. At the highest
        // detent the value is 0 and this is a no-op.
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
