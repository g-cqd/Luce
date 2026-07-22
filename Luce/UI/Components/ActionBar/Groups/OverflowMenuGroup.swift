import SwiftUI

/// Overflow ("More") menu hosting secondary editor actions.
///
/// On compact size class, prepends Photo Info + Presets so they remain
/// reachable when the bar collapses Content Discovery into a single
/// Library toggle. On all layouts: Copy/Paste edits, Settings Guide,
/// and a destructive Reset (with confirmation dialog).
///
/// Renders the menu label via the ambient `MoreMenuStyle`, so visual
/// chrome (icon size, background, accent) follows the user's themed
/// style without leaking into this atom. Owns the reset-confirmation
/// dialog locally so the dialog stays attached to the Menu that opens
/// it.
struct OverflowMenuGroup: View {
    let actions: OverflowMenuActions

    @Environment(\.haptics) private var haptics
    @Environment(\.moreMenuStyle) private var style

    @State private var showResetConfirmation = false

    var body: some View {
        Menu {
            if actions.isCompact {
                Button {
                    actions.onShowMetadata()
                } label: {
                    Label("Photo Info", systemImage: "info.circle")
                }

                Button {
                    actions.onShowLayers()
                } label: {
                    Label("Layers", systemImage: "square.3.layers.3d")
                }

                Button {
                    actions.onShowPresets()
                } label: {
                    Label("Presets", systemImage: "slider.horizontal.below.square.filled.and.square")
                }

                Divider()
            }

            Button {
                actions.onCopy()
            } label: {
                Label("Copy Edits", systemImage: "doc.on.doc")
            }
            .keyboardShortcut("c", modifiers: .command)

            Button {
                actions.onPaste()
            } label: {
                Label("Paste Edits", systemImage: "doc.on.clipboard")
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(!actions.canPaste)

            Button {
                actions.onImportXMPSidecar()
            } label: {
                Label("Import XMP Sidecar…", systemImage: "doc.badge.gearshape")
            }
            .disabled(!actions.canImportXMPSidecar)

            Divider()

            Toggle(
                isOn: Binding(
                    get: { actions.showHistogram },
                    set: { _ in actions.onToggleHistogram() }
                )
            ) {
                Label("Histogram", systemImage: "chart.bar.xaxis")
            }

            Button {
                actions.onShowSettingsGuide()
            } label: {
                Label("Settings Guide", systemImage: "book")
            }

            Button {
                actions.onShowPipelineSettings()
            } label: {
                Label("Pipeline Settings", systemImage: "gearshape.2")
            }

            Divider()

            Button(role: .destructive) {
                showResetConfirmation = true
            } label: {
                Label("Reset All Edits", systemImage: "arrow.counterclockwise")
            }
            .disabled(!actions.hasChanges)
        } label: {
            AnyView(
                style.makeBody(
                    configuration: MoreMenuStyleConfiguration(
                        title: "More",
                        systemImage: "ellipsis.circle"
                    )
                )
            )
        }
        .confirmationDialog(
            "Reset All Edits",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) {
                haptics.warning()
                actions.onReset()
            }
        }
    }
}
