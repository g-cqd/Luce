import SwiftUI

/// Compact bar shown at the drawer's minimum detent — quick actions only.
///
/// Bypasses the `ActionBar` shell because the drawer host already
/// applies its own chrome (`.glassEffect`, `labelStyle`, `font`);
/// running through the editor-action-bar style would double-stack it.
struct CompactActionBar: View {
    let models: EditorActionModels

    var body: some View {
        HStack(spacing: 16) {
            ImportGroup(actions: models.imports)

            Spacer()

            ContentDiscoveryGroup(actions: models.contentDiscovery)

            // Photo Info + Presets are inline (in addition to the
            // overflow menu) so the affordances stay reachable at the
            // minimum detent. Callbacks come from
            // `models.contentDiscovery` so wiring is single-sourced.
            Button {
                models.contentDiscovery.onShowMetadata()
            } label: {
                Label("Photo Info", systemImage: "info.circle")
            }

            Button {
                models.contentDiscovery.onShowLayers()
            } label: {
                Label("Layers", systemImage: "square.3.layers.3d")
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
