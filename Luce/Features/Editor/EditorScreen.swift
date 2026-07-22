import SwiftUI
import simd

/// Top-level editor shell. Owns chrome, fullscreen state, import
/// coordinator, sheet presentation, the undo manager hookup, and error
/// alerts. Layout branching lives in `EditorLayout`; action wiring lives
/// in `EditorActionModelBuilder`.
struct EditorScreen: View {
    @Bindable var presenter: EditorPresenter
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager

    @State private var chrome = ChromeController()
    @State private var importCoordinator = EditorImportCoordinator()

    // Sheets, fullscreen, inspector visibility, and the compact-library
    // drawer all live on `Router` so they can be driven from deep links
    // and App Intents.

    private var hasImage: Bool { presenter.document.originalImage != nil }
    private var isCompact: Bool { hSizeClass == .compact }
    private var isCompactPortrait: Bool { hSizeClass == .compact && vSizeClass == .regular }
    private var isCompactLandscape: Bool { vSizeClass == .compact && hSizeClass == .compact }

    var body: some View {
        @Bindable var router = router
        Group {
            if router.isFullscreen {
                fullscreenLayout
            } else {
                EditorLayout(
                    isCompactPortrait: isCompactPortrait,
                    isCompactLandscape: isCompactLandscape,
                    hasImage: hasImage,
                    libraryOpen: router.isCompactLibraryOpen,
                    inspectorVisible: inspectorBinding,
                    actionBar: { EditorActionBar(models: actionModels) },
                    compactActionBar: { CompactActionBar(models: actionModels) },
                    canvas: { canvas },
                    panel: { InspectorScreen(presenter: presenter) },
                    librarySection: { compactLibrarySectionContent }
                )
            }
        }
        .toolbar(router.isFullscreen ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if router.isFullscreen {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        toggleFullscreen()
                    } label: {
                        Label("Exit Fullscreen", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                }
            }
            // No ToolbarItemGroup(placement: .keyboard) — on iOS 26 it
            // triggers a UIKit observation feedback loop on
            // _UIFloatingBarContainerView / ScrollPocketCollectorModel that
            // bleeds memory until jetsam. Keyboard dismisses via
            // scrollDismissesKeyboard(.interactively) on the inspector scroll
            // and tap-outside on the canvas.
        }
        .sheet(item: $router.sheet) { modal in
            switch modal {
                case .export:
                    ExportSheetContent(presenter: presenter)
                case .presets(let focus):
                    PresetsSheetContent(presenter: presenter, initialFocus: focus)
                case .savePreset:
                    SavePresetSheetContent(presenter: presenter)
                case .metadata:
                    PhotoMetadataSheet(asset: presenter.document.asset)
                case .settingsGuide(let level):
                    SettingsGuideSheet(initialLevel: level)
                case .pipelineSettings:
                    PipelineSettingsScreen()
                case .layers:
                    LayerSheetContent(adjustments: presenter.adjustments)
            }
        }
        .editorImportSources(
            coordinator: importCoordinator,
            onLoadPhotoItem: { item in await presenter.loadImage(from: item) },
            onLoadURL: { url in presenter.loadImage(from: url) },
            onLoadXMPSidecar: { url in presenter.importXMPSidecar(from: url) }
        )
        .onDisappear { chrome.cancel() }
        .onAppear { presenter.setUndoManager(undoManager) }
        .alert(
            "Error",
            isPresented: Binding(
                get: { presenter.errorMessage != nil },
                set: { if !$0 { presenter.errorMessage = nil } }
            )
        ) {
            Button("OK") { presenter.errorMessage = nil }
        } message: {
            if let message = presenter.errorMessage { Text(message) }
        }
    }

    // MARK: - Action models

    /// Recomputed per render so the regular and compact bars can't drift —
    /// the cost is seven small struct allocations plus trailing closures.
    private var actionModels: EditorActionModels {
        EditorActionModelBuilder.build(
            presenter: presenter,
            router: router,
            importCoordinator: importCoordinator,
            isCompact: isCompact,
            isRegular: hSizeClass == .regular || hSizeClass == nil,
            toggleCompactLibrary: toggleCompactLibrary,
            toggleFullscreen: toggleFullscreen,
            toggleBeforeAfter: toggleBeforeAfter
        )
    }

    // MARK: - Canvas

    private var canvas: some View {
        let displayedImage: CGImage? = {
            switch presenter.viewMode {
                case .edited:
                    return presenter.processedImage
                case .showingBefore:
                    return presenter.baselineProcessedImage ?? presenter.processedImage
            }
        }()
        // Passing `nil` (rather than an always-installed closure that
        // bails internally) lets `ImageCanvas` fall through to its
        // single-tap path so chrome / fullscreen behaviour is unchanged
        // on every photo where no depth-aware effect is engaged.
        let focusTap: ((SIMD2<Float>) -> Void)? =
            presenter.isFocusPullGestureActive
            ? { [coordinator = presenter.focusPullCoordinator] uv in coordinator.handleTap(uv: uv) }
            : nil
        return ImageCanvas(
            image: displayedImage,
            isProcessing: presenter.isProcessing,
            hqOverlay: presenter.viewMode == .edited ? presenter.hqOverlay : nil,
            isHDR: presenter.isCanvasHDR,
            onOpenPhotoPicker: { importCoordinator.showPhotoPicker = true },
            onViewportSettled: { rect, pixelSize in
                presenter.updateHQViewport(normalizedRect: rect, pixelSize: pixelSize)
            },
            onCanvasPixelSizeChanged: { size in
                presenter.updatePreviewCanvasPixelSize(size)
            },
            onPreviewBefore: { isHolding in
                presenter.viewMode = isHolding ? .showingBefore : .edited
            },
            onToggleBeforeAfter: toggleBeforeAfter,
            onFocusTap: focusTap,
            focusReticle: presenter.focusPullCoordinator.reticle?.uv
        )
        // Drop target is attached at the body root via `.editorImportSources`.
        .overlay(alignment: .topLeading) {
            if presenter.showHistogram && hasImage {
                HistogramView(histogram: presenter.histogram)
                    .frame(width: 220)
                    .transition(.opacity)
            }
        }
    }

    /// `.inspector(isPresented:)` wants a `Binding<Bool>`, not a keypath
    /// into `@Bindable var router` — bridge through a computed binding.
    /// The router is `@Observable` so SwiftUI's tracker still picks up
    /// changes.
    private var inspectorBinding: Binding<Bool> {
        Binding(
            get: { router.isInspectorVisible },
            set: { router.setInspector($0) }
        )
    }

    // MARK: - Compact library shelf

    /// Inline carousel rendered above the action bar inside the drawer.
    /// No glass — the drawer's black surface reads through. The Library
    /// toolbar button doubles as the close affordance via a symbol-replace
    /// morph, so no in-carousel close button.
    @ViewBuilder
    private var compactLibrarySectionContent: some View {
        if router.isCompactLibraryOpen {
            CompactLibrarySection(presenter: presenter)
                .frame(maxWidth: .infinity)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    // MARK: - Fullscreen

    private var fullscreenLayout: some View {
        let displayedImage: CGImage? = {
            switch presenter.viewMode {
                case .edited:
                    return presenter.processedImage
                case .showingBefore:
                    return presenter.baselineProcessedImage ?? presenter.processedImage
            }
        }()
        // Forwarding focus-pull through FullscreenCanvasChrome (rather
        // than only the windowed path) keeps tap-to-focus available
        // while chrome is hidden — taps on the photo move the focus
        // plane instead of just toggling chrome.
        let focusTap: ((SIMD2<Float>) -> Void)? =
            presenter.isFocusPullGestureActive
            ? { [coordinator = presenter.focusPullCoordinator] uv in coordinator.handleTap(uv: uv) }
            : nil
        return FullscreenCanvasChrome(
            image: displayedImage,
            isProcessing: presenter.isProcessing,
            hqOverlay: presenter.viewMode == .edited ? presenter.hqOverlay : nil,
            isHDR: presenter.isCanvasHDR,
            onViewportSettled: { rect, pixelSize in
                presenter.updateHQViewport(normalizedRect: rect, pixelSize: pixelSize)
            },
            onCanvasPixelSizeChanged: { size in
                presenter.updatePreviewCanvasPixelSize(size)
            },
            onExitFullscreen: toggleFullscreen,
            chrome: chrome,
            onFocusTap: focusTap,
            focusReticle: presenter.focusPullCoordinator.reticle?.uv
        )
    }

    // MARK: - Toggle helpers

    private func toggleBeforeAfter() {
        presenter.viewMode = (presenter.viewMode == .showingBefore) ? .edited : .showingBefore
    }

    private func toggleCompactLibrary() {
        let open = router.isCompactLibraryOpen
        if reduceMotion {
            if open { router.closeCompactLibrary() } else { router.openCompactLibrary() }
        } else {
            withAnimation(.interactiveSpring) {
                if open { router.closeCompactLibrary() } else { router.openCompactLibrary() }
            }
        }
    }

    private func toggleFullscreen() {
        if reduceMotion {
            router.toggleFullscreen()
        } else {
            withAnimation(.default) {
                router.toggleFullscreen()
            }
        }
        if router.isFullscreen {
            chrome.scheduleHide(reduceMotion: reduceMotion)
        } else {
            chrome.reset()
        }
    }
}
