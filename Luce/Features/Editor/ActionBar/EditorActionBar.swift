import SwiftUI

/// Primary editor action bar. Adapts between compact (single Import
/// menu, promoted Fullscreen button) and regular (separate Photo
/// Library / Open File buttons, Inspector + window-level Fullscreen
/// controls).
///
/// Composes group atoms via `ActionBar { leading; trailing }`; each
/// group encapsulates its own compact-vs-regular variation.
struct EditorActionBar: View {
    let models: EditorActionModels

    var body: some View {
        ActionBar(
            isCompact: models.isCompact,
            hasImage: models.hasImage,
            leading: { leadingGroups },
            trailing: { trailingGroups }
        )
    }

    // MARK: - Leading composition

    @ViewBuilder
    private var leadingGroups: some View {
        ImportGroup(actions: models.imports)

        if models.hasImage {
            // Tighter inter-group spacing on compact keeps more
            // affordances visible inside the bar's pill.
            Spacer().frame(width: models.isCompact ? 4 : 8)

            HistoryGroup(actions: models.history)
        }
    }

    // MARK: - Trailing composition

    @ViewBuilder
    private var trailingGroups: some View {
        if models.hasImage {
            ContentDiscoveryGroup(actions: models.contentDiscovery)

            // Regular layouts get visual breath between discovery and
            // view-mode; on compact the cluster collapses to a single
            // icon and the spacer would read as wasted space.
            if !models.isCompact {
                Spacer().frame(width: 8)
            }

            ViewModeGroup(actions: models.viewMode)
            ExportGroup(actions: models.export)

            if models.isCompact {
                CompactFullscreenGroup(
                    onToggleFullscreen: models.windowControls.onToggleFullscreen
                )
            }

            OverflowMenuGroup(actions: models.overflow)

            if models.isRegular {
                WindowControlsGroup(actions: models.windowControls)
            }
        }
    }
}
