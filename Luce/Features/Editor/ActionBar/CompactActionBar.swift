import SwiftUI

/// Compact bar shown at the drawer's minimum detent — quick actions only.
///
/// Phase C (Editor UI Decomposition): consumes a single
/// `EditorActionModels` instead of an individual prop list. The bar
/// still bypasses the `ActionBar` shell because its drawer host already
/// applies its own chrome (`.glassEffect`, `labelStyle`, `font`) — wiring
/// it through the editor-action-bar style would double-stack the chrome.
struct CompactActionBar: View {

    let models: EditorActionModels

    var body: some View {
        HStack(spacing: 16) {
            ImportGroup(actions: models.imports)

            Spacer()

            ContentDiscoveryGroup(actions: models.contentDiscovery)

            // The compact drawer surfaces Photo Info + Presets as their
            // own buttons (in addition to the overflow menu) — keep them
            // inline here so the affordances match the pre-refactor bar.
            // Reuses the callbacks already declared on
            // `models.contentDiscovery` so wiring stays single-sourced.
            Button {
                models.contentDiscovery.onShowMetadata()
            } label: {
                Label("Photo Info", systemImage: "info.circle")
            }

            Button {
                models.contentDiscovery.onShowPresets()
            } label: {
                Label("Presets", systemImage: "slider.horizontal.below.square.filled.and.square")
            }

            ViewModeGroup(actions: models.viewMode)

            ExportGroup(actions: models.export)

            CompactFullscreenGroup(
                onToggleFullscreen: models.windowControls.onToggleFullscreen
            )

            OverflowMenuGroup(actions: models.overflow)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, 16)
    }
}
