import SwiftUI

/// Primary editor action bar.
///
/// Adapts between compact (single Import menu,
/// promoted Fullscreen button) and regular (separate Photo Library / Open
/// File buttons, Inspector + window-level Fullscreen controls).
///
/// Phase C (Editor UI Decomposition): collapses the previous 14-prop
/// surface into a single `EditorActionModels`. Composes group atoms via
/// `ActionBar { leading; trailing }`; each group encapsulates its own
/// compact-vs-regular variation.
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
            // Inter-group separator: tighter on compact to keep more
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

            // Visual breath between the discovery cluster and the
            // view-mode toggles on regular layouts; compact already
            // collapses the cluster to a single icon so the spacer
            // reads as wasted space.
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
