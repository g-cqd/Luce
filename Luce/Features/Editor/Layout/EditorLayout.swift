import SwiftUI

/// Composable shell that routes between the editor's non-fullscreen layout shapes.
///
/// The supported layout branches:
///
/// 1. **macOS** (any size class): canvas + top-overlay action bar +
///    trailing `.inspector(...)` panel.
/// 2. **iOS compact portrait + image loaded**: `BottomDrawerContainer`
///    wrapping action bar / compact bar / library section / panel.
/// 3. **iOS compact portrait + no image**: canvas + bottom-overlay
///    action bar (no drawer, no inspector — nothing to inspect yet).
/// 4. **iOS compact landscape + image loaded**: `SideDrawerContainer`.
/// 5. **iOS compact landscape + no image**: canvas + bottom-trailing
///    overlay action bar.
/// 6. **iOS regular** (the `else` branch): canvas + top-overlay action
///    bar + trailing `.inspector(...)` panel — same shape as macOS.
///
/// Phase D (Editor UI Decomposition): lifts the layout branching out of
/// `EditorScreen` so the screen owns only invariants (chrome, alerts,
/// import sources, undo manager) and hands typed slots in. The shell is
/// stateless — every input is a value or a `Binding<Bool>` for the
/// inspector. Hosts decide what to render in each slot.
struct EditorLayout<
    ActionBar: View,
    CompactBar: View,
    Canvas: View,
    Panel: View,
    LibrarySection: View
>: View {
    /// `true` when `hSizeClass == .compact && vSizeClass == .regular`.
    let isCompactPortrait: Bool
    /// `true` when `hSizeClass == .compact && vSizeClass == .compact`.
    let isCompactLandscape: Bool
    /// `true` when a document is loaded.
    ///
    /// Gates drawer-vs-overlay choice
    /// and the inspector pane on regular-class layouts.
    let hasImage: Bool
    /// Drives the compact drawer's library-section visibility and
    /// detent forcing.
    let libraryOpen: Bool
    /// Two-way binding to the trailing inspector pane visibility on.
    ///
    /// regular-class layouts. Wrapped here in a `Binding<Bool>` because
    /// `.inspector(isPresented:)` requires a binding (not a keypath into
    /// `@Bindable var router`).
    let inspectorVisible: Binding<Bool>

    @ViewBuilder var actionBar: () -> ActionBar
    @ViewBuilder var compactActionBar: () -> CompactBar
    @ViewBuilder var canvas: () -> Canvas
    @ViewBuilder var panel: () -> Panel
    @ViewBuilder var librarySection: () -> LibrarySection

    var body: some View {
        #if os(macOS)
            macInspectorLayout
        #else
            if isCompactPortrait {
                if hasImage {
                    BottomDrawerContainer(
                        libraryOpen: libraryOpen,
                        actionBar: actionBar,
                        compactBar: compactActionBar,
                        librarySection: librarySection,
                        panel: panel,
                        canvas: canvas
                    )
                } else {
                    bottomOverlayLayout
                }
            } else if isCompactLandscape {
                if hasImage {
                    SideDrawerContainer(
                        libraryOpen: libraryOpen,
                        actionBar: actionBar,
                        librarySection: librarySection,
                        panel: panel,
                        canvas: canvas
                    )
                } else {
                    bottomTrailingOverlayLayout
                }
            } else {
                macInspectorLayout
            }
        #endif
    }

    // MARK: - Layouts

    /// Canvas + top-overlay action bar + trailing `.inspector(...)`.
    ///
    /// panel. Used on macOS and on iOS regular size class. The
    /// inspector is gated on `hasImage` — there's nothing to inspect on
    /// an empty editor.
    private var macInspectorLayout: some View {
        canvas()
            .overlay(alignment: .top) {
                actionBar()
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .inspector(
                isPresented: hasImage ? inspectorVisible : .constant(false)
            ) {
                panel()
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 450)
            }
    }

    /// Canvas + bottom-pinned overlay action bar.
    ///
    /// Used on iOS compact
    /// portrait when no document is loaded. `ignoresSafeArea(.container,
    /// edges: .bottom)` lets the canvas extend behind the home-indicator
    /// region so the overlay floats just above it.
    private var bottomOverlayLayout: some View {
        canvas()
            .overlay(alignment: .bottom) {
                actionBar()
                    .padding(10)
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
            .ignoresSafeArea(.container, edges: .bottom)
    }

    /// Canvas + bottom-trailing overlay action bar.
    ///
    /// Used on iOS compact
    /// landscape when no document is loaded — keeps the bar out of the
    /// thumb-reach centre.
    private var bottomTrailingOverlayLayout: some View {
        canvas()
            .overlay(alignment: .bottomTrailing) {
                actionBar()
                    .padding(10)
                    .glassEffect(in: .capsule)
                    .padding(16)
            }
            .ignoresSafeArea(.container, edges: .bottom)
    }
}
