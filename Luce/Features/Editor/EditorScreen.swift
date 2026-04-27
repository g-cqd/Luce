import SwiftUI

/// Top-level editor shell. Owns chrome, fullscreen state, import
/// coordinator, sheet presentation, the undo manager hookup, and error
/// alerts. Layout branching lives in `EditorLayout`; action wiring lives
/// in `EditorActionModelBuilder`. The screen itself just composes the
/// pieces and decides what each layout slot contains.
struct EditorScreen: View {

    @Bindable var presenter: EditorPresenter
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager

    /// Transient chrome / import state kept local. `chrome` is a tiny
    /// per-screen UIKit-adjacent controller; `importCoordinator` owns
    /// the PhotosPicker / file-importer flags that have no external
    /// entry points.
    @State private var chrome = ChromeController()
    @State private var importCoordinator = EditorImportCoordinator()

    // Sheets, fullscreen, inspector visibility, and the compact-library
    // drawer all live on `Router` so they can be driven from deep links
    // and App Intents. See `Luce/Navigation/Router.swift`.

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
            // NOTE: Intentionally no ToolbarItemGroup(placement: .keyboard).
            // Inserting it on iOS 26 triggers a UIKit observation feedback
            // loop on _UIFloatingBarContainerView / ScrollPocketCollectorModel
            // that bleeds memory until jetsam. Keyboard dismisses via
            // scrollDismissesKeyboard(.interactively) on the inspector scroll
            // and tap-outside on the canvas.
        }
        .sheet(item: $router.sheet) { modal in
            switch modal {
                case .export:
                    ExportSheetContent(presenter: presenter)
                case .presets:
                    // NOTE: focus id is threaded through `router.sheet` so deep
                    // links land on a specific preset. The list sheet reads it
                    // off the modal case once `PresetsSheetContent` grows the
                    // API to accept an initial focus (tracked separately).
                    PresetsSheetContent(presenter: presenter)
                case .savePreset:
                    // The save sub-flow currently lives inside the presets sheet
                    // as a row; route here until the dedicated save sheet lands.
                    PresetsSheetContent(presenter: presenter)
                case .metadata:
                    PhotoMetadataSheet(asset: presenter.document.asset)
                case .settingsGuide:
                    // `level` from the modal case becomes the SettingsGuideSheet's
                    // initial level once that API exists (tracked separately).
                    SettingsGuideSheet()
            }
        }
        .editorImportSources(
            coordinator: importCoordinator,
            onLoadPhotoItem: { item in await presenter.loadImage(from: item) },
            onLoadURL: { url in presenter.loadImage(from: url) }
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

    /// Single source of truth for the action models. Recomputed per
    /// render — the cost is just seven small struct allocations and a
    /// handful of trailing closures, and recomputing avoids drift
    /// between the regular bar and the compact bar.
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
        return ImageCanvas(
            image: displayedImage,
            isProcessing: presenter.isProcessing,
            hqOverlay: presenter.viewMode == .edited ? presenter.hqOverlay : nil,
            onOpenPhotoPicker: { importCoordinator.showPhotoPicker = true },
            onViewportSettled: { rect, pixelSize in
                presenter.updateHQViewport(normalizedRect: rect, pixelSize: pixelSize)
            },
            onPreviewBefore: { isHolding in
                presenter.viewMode = isHolding ? .showingBefore : .edited
            },
            onToggleBeforeAfter: toggleBeforeAfter
        )
        // Drop target is attached at the body root via `.editorImportSources`.
    }

    /// `.inspector(isPresented:)` wants a `Binding<Bool>`, not a keypath
    /// into `@Bindable var router`. Route it through a computed binding
    /// that reads from / writes to `router.isInspectorVisible`. The
    /// router is `@Observable` so SwiftUI's tracker still picks up
    /// changes.
    private var inspectorBinding: Binding<Bool> {
        Binding(
            get: { router.isInspectorVisible },
            set: { router.setInspector($0) }
        )
    }

    // MARK: - Compact library shelf

    /// Inline carousel rendered inside the drawer body, just above the
    /// action bar. No glass — the drawer itself is on a black surface
    /// so the carousel reads as part of it. The Library toolbar button
    /// doubles as the close affordance via a symbol-replace morph, so
    /// no in-carousel close button.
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
        return FullscreenCanvasChrome(
            image: displayedImage,
            isProcessing: presenter.isProcessing,
            hqOverlay: presenter.viewMode == .edited ? presenter.hqOverlay : nil,
            onViewportSettled: { rect, pixelSize in
                presenter.updateHQViewport(normalizedRect: rect, pixelSize: pixelSize)
            },
            onExitFullscreen: toggleFullscreen,
            chrome: chrome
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
