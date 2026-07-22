import SwiftUI

/// Bottom sheet hosting the generic edit-layer stack — the relocated
/// ``LayerStackPanel`` (add / duplicate / reorder / enable / opacity / blend /
/// remove, and select-to-focus). Presented by `EditorScreen.sheet(item:)` when
/// the router raises `Modal.layers`, reached from the "Layers" affordance in the
/// editor action bar.
///
/// This sheet and the adjustment controls are **mutually exclusive**: the layer
/// panel no longer sits inline in `InspectorScreen`, so the only place to manage
/// layers is here, and while the sheet is up it covers the controls. Selecting a
/// row focuses that layer (``AdjustmentPresenter/focus(_:)`` →
/// `ImageDocument.focusLayer`), so dismissing the sheet returns to editing that
/// layer's snapshot. Every layer op still routes through the presenter and stays
/// exactly one undo step — only the panel's *home* moved.
///
/// Chrome mirrors `SavePresetSheetContent`: a `NavigationStack` with an inline
/// title, a `Done` confirmation button, and an add-layer menu in the leading
/// toolbar (so the panel's own header is suppressed via `showsHeader: false`).
/// Presented as a resizable bottom sheet (`medium` / `large` detents) with a
/// drag indicator — swiping down or tapping Done returns to the controls.
struct LayerSheetContent: View {
    let adjustments: AdjustmentPresenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.haptics) private var haptics

    var body: some View {
        NavigationStack {
            LayerStackPanel(adjustments: adjustments, showsHeader: false)
                .navigationTitle("Layers")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    // `.primaryAction` + `.confirmationAction` are cross-platform
                    // (unlike `.topBarLeading`); both land trailing on iOS.
                    ToolbarItem(placement: .primaryAction) {
                        addMenu
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// Add / duplicate affordance. Routes through the same presenter intents the
    /// in-panel header uses, so each add stays exactly one undo step and focuses
    /// the new layer.
    private var addMenu: some View {
        Menu {
            Button {
                adjustments.addLayer()
                haptics.lightImpact()
            } label: {
                Label("New Layer", systemImage: "plus.square")
            }
            Button {
                adjustments.duplicateFocusedLayer()
                haptics.lightImpact()
            } label: {
                Label("Duplicate Focused Layer", systemImage: "plus.square.on.square")
            }
        } label: {
            Label("Add Layer", systemImage: "plus")
        }
        .accessibilityLabel("Add layer")
        .accessibilityHint("Add a new edit layer or duplicate the focused one")
    }
}
