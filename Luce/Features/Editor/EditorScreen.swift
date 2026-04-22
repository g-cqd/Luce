import SwiftUI

/// Top-level editor shell. Owns chrome, fullscreen state, import
/// coordinator, and inspector visibility. Composes the canvas, action
/// bars, drawers, sheets, and the compact library carousel.
struct EditorScreen: View {

    @Bindable var presenter: EditorPresenter
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager

    @State private var isFullscreen = false
    @State private var showInspector = true
    @State private var chrome = ChromeController()
    @State private var importCoordinator = EditorImportCoordinator()
    @State private var showMetadata = false
    @State private var showPresets = false
    @State private var showSettingsGuide = false
    @State private var showCompactLibrary = false

    private var hasImage: Bool { presenter.document.originalImage != nil }
    private var isCompact: Bool { hSizeClass == .compact }
    private var isCompactPortrait: Bool { hSizeClass == .compact && vSizeClass == .regular }
    private var isCompactLandscape: Bool { vSizeClass == .compact && hSizeClass == .compact }

    var body: some View {
        Group {
            if isFullscreen {
                fullscreenLayout
            } else {
                editorLayout
            }
        }
        .toolbar(isFullscreen ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if isFullscreen {
                ToolbarItem(placement: .primaryAction) {
                    Button { toggleFullscreen() } label: {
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
        .sheet(isPresented: $presenter.showExportSheet) {
            ExportSheetContent(presenter: presenter)
        }
        .sheet(isPresented: $showMetadata) {
            PhotoMetadataSheet(asset: presenter.document.asset)
        }
        .sheet(isPresented: $showPresets) {
            PresetsSheetContent(presenter: presenter)
        }
        .sheet(isPresented: $showSettingsGuide) {
            SettingsGuideSheet()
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

    // MARK: - Action bars

    private var actionBar: some View {
        EditorActionBar(
            hasImage: hasImage,
            isCompact: isCompact,
            isRegular: hSizeClass == .regular || hSizeClass == nil,
            canUndo: presenter.canUndo,
            canRedo: presenter.canRedo,
            isApplyingUndoRedo: presenter.isApplyingUndoRedo,
            canPasteEdits: presenter.canPasteEdits,
            hasChanges: presenter.document.parameters.hasChanges,
            showCompactLibrary: showCompactLibrary,
            showInspector: showInspector,
            hasRAWData: presenter.document.hasRAWData,
            isFastPreviewActive: presenter.document.isShowingEmbeddedPreview,
            isShowingBefore: presenter.viewMode == .showingBefore,
            onShowPhotoPicker: { importCoordinator.showPhotoPicker = true },
            onShowFileImporter: { importCoordinator.showFileImporter = true },
            onUndo: { presenter.undo() },
            onRedo: { presenter.redo() },
            onToggleCompactLibrary: toggleCompactLibrary,
            onShowMetadata: { showMetadata = true },
            onShowPresets: { showPresets = true },
            onShowSettingsGuide: { showSettingsGuide = true },
            onShowExport: { presenter.showExportSheet = true },
            onToggleFullscreen: toggleFullscreen,
            onToggleInspector: { showInspector.toggle() },
            onToggleFastPreview: { presenter.toggleFastPreview() },
            onToggleBeforeAfter: toggleBeforeAfter,
            onCopyEdits: { presenter.copyCurrentEdits() },
            onPasteEdits: { presenter.pasteCopiedEdits() },
            onReset: { presenter.reset() }
        )
    }

    private var compactActionBar: some View {
        CompactActionBar(
            showCompactLibrary: showCompactLibrary,
            canPasteEdits: presenter.canPasteEdits,
            hasChanges: presenter.document.parameters.hasChanges,
            hasRAWData: presenter.document.hasRAWData,
            isFastPreviewActive: presenter.document.isShowingEmbeddedPreview,
            isShowingBefore: presenter.viewMode == .showingBefore,
            onShowPhotoPicker: { importCoordinator.showPhotoPicker = true },
            onShowFileImporter: { importCoordinator.showFileImporter = true },
            onToggleCompactLibrary: toggleCompactLibrary,
            onShowMetadata: { showMetadata = true },
            onShowPresets: { showPresets = true },
            onShowSettingsGuide: { showSettingsGuide = true },
            onShowExport: { presenter.showExportSheet = true },
            onToggleFullscreen: toggleFullscreen,
            onToggleFastPreview: { presenter.toggleFastPreview() },
            onToggleBeforeAfter: toggleBeforeAfter,
            onCopyEdits: { presenter.copyCurrentEdits() },
            onPasteEdits: { presenter.pasteCopiedEdits() },
            onReset: { presenter.reset() }
        )
    }

    private func toggleBeforeAfter() {
        presenter.viewMode = (presenter.viewMode == .showingBefore) ? .edited : .showingBefore
    }

    // MARK: - Normal layout

    @ViewBuilder
    private var editorLayout: some View {
        let displayedImage: CGImage? = {
            switch presenter.viewMode {
            case .edited:
                return presenter.processedImage
            case .showingBefore:
                return presenter.baselineProcessedImage ?? presenter.processedImage
            }
        }()
        let canvas = ImageCanvas(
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

        #if os(macOS)
        canvas
            .overlay(alignment: .top) {
                actionBar
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .inspector(isPresented: hasImage ? $showInspector : .constant(false)) {
                InspectorScreen(presenter: presenter)
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 450)
            }
        #else
        if isCompactPortrait {
            if hasImage {
                BottomDrawerContainer(
                    libraryOpen: showCompactLibrary,
                    actionBar: { actionBar },
                    compactBar: { compactActionBar },
                    librarySection: { compactLibrarySectionContent },
                    panel: { InspectorScreen(presenter: presenter) },
                    canvas: { canvas }
                )
            } else {
                canvas
                    .overlay(alignment: .bottom) {
                        actionBar
                            .padding(10)
                            .glassEffect(in: .capsule)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                    }
                    .ignoresSafeArea(.container, edges: .bottom)
            }
        } else if isCompactLandscape {
            if hasImage {
                SideDrawerContainer(
                    libraryOpen: showCompactLibrary,
                    actionBar: { actionBar },
                    librarySection: { compactLibrarySectionContent },
                    panel: { InspectorScreen(presenter: presenter) },
                    canvas: { canvas }
                )
            } else {
                canvas
                    .overlay(alignment: .bottomTrailing) {
                        actionBar
                            .padding(10)
                            .glassEffect(in: .capsule)
                            .padding(16)
                    }
                    .ignoresSafeArea(.container, edges: .bottom)
            }
        } else {
            canvas
                .overlay(alignment: .top) {
                    actionBar
                        .glassEffect(in: .capsule)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }
                .inspector(isPresented: hasImage ? $showInspector : .constant(false)) {
                    InspectorScreen(presenter: presenter)
                        .inspectorColumnWidth(min: 260, ideal: 320, max: 450)
                }
        }
        #endif
    }

    // MARK: - Compact library shelf

    /// Inline carousel rendered inside the drawer body, just above the action
    /// bar. No glass — the drawer itself is on a black surface so the carousel
    /// reads as part of it. The Library toolbar button doubles as the close
    /// affordance via a symbol-replace morph, so no in-carousel close button.
    @ViewBuilder
    private var compactLibrarySectionContent: some View {
        if showCompactLibrary {
            CompactLibrarySection(presenter: presenter)
                .frame(maxWidth: .infinity)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private func toggleCompactLibrary() {
        if reduceMotion {
            showCompactLibrary.toggle()
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                showCompactLibrary.toggle()
            }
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

    private func toggleFullscreen() {
        if reduceMotion {
            isFullscreen.toggle()
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                isFullscreen.toggle()
            }
        }
        if isFullscreen {
            chrome.scheduleHide(reduceMotion: reduceMotion)
        } else {
            chrome.reset()
        }
    }
}
