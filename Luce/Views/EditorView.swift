import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Holds a cancellable `Task` without participating in SwiftUI's value comparison,
/// avoiding spurious view updates when the task reference changes.
@MainActor
private final class TaskHolder {
    private var generation: UInt = 0

    private var task: Task<Void, Never>? {
        willSet { task?.cancel() }
    }

    func replace(with operation: @escaping @MainActor () async -> Void) {
        generation &+= 1
        let currentGeneration = generation
        task = Task { [weak self] in
            await operation()
            guard let self, self.generation == currentGeneration else { return }
            self.task = nil
        }
    }

    func cancel() { task = nil }
}

struct EditorView: View {

    @Bindable var viewModel: EditorViewModel
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager

    @State private var isFullscreen = false
    @State private var showInspector = true
    @State private var chromeVisible = true
    @State private var chromeHolder = TaskHolder()
    @State private var photoImportHolder = TaskHolder()
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var showMetadata = false
    @State private var showPresets = false
    @State private var showResetConfirmation = false
    @State private var showCompactLibrary = false

    private var hasImage: Bool {
        viewModel.document.originalImage != nil
    }

    private var isCompactPortrait: Bool {
        hSizeClass == .compact && vSizeClass == .regular
    }

    private var isCompactLandscape: Bool {
        vSizeClass == .compact && hSizeClass == .compact
    }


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
        .sheet(isPresented: $viewModel.showExportSheet) {
            ExportSheetContent(viewModel: viewModel)
        }
        .sheet(isPresented: $showMetadata) {
            PhotoMetadataSheet(asset: viewModel.document.asset)
        }
        .sheet(isPresented: $showPresets) {
            PresetsSheetContent(viewModel: viewModel)
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItem,
            matching: .images
        )
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            photoImportHolder.replace {
                // Clearing the bound selection while PhotosPicker is still
                // dismissing can wedge the picker handoff on first import.
                await viewModel.loadImage(from: item)
                selectedPhotoItem = nil
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: Self.supportedImageTypes,
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                viewModel.loadImage(from: url)
            }
        }
        .onDisappear {
            chromeHolder.cancel()
            photoImportHolder.cancel()
        }
        .onAppear { viewModel.setUndoManager(undoManager) }
        .alert(
            "Error",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )
        ) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            if let message = viewModel.errorMessage {
                Text(message)
            }
        }
    }

    // MARK: - Action Bar

    private var isCompact: Bool {
        hSizeClass == .compact
    }

    private var actionBar: some View {
        HStack(spacing: isCompact ? 12 : 16) {

            // --- Leading group: Import ---
            if isCompact {
                Menu {
                    Button { showPhotoPicker = true } label: {
                        Label("Photo Library", systemImage: "photo.on.rectangle")
                    }
                    Button { showFileImporter = true } label: {
                        Label("Open File", systemImage: "folder")
                    }
                } label: {
                    Label("Import", systemImage: "photo.badge.plus")
                }
            } else {
                Button { showPhotoPicker = true } label: {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }

                Button { showFileImporter = true } label: {
                    Label("Open File", systemImage: "folder")
                }
            }

            // Open File keyboard shortcut (always active)
            Color.clear.frame(width: 0, height: 0)
                .keyboardShortcut("o", modifiers: .command)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if hasImage {
                // --- Leading group: History ---
                Spacer().frame(width: isCompact ? 4 : 8)

                Button { viewModel.undo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!viewModel.canUndo || viewModel.isApplyingUndoRedo)

                Button { viewModel.redo() } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!viewModel.canRedo || viewModel.isApplyingUndoRedo)
            }

            Spacer()

            if hasImage {
                // --- Trailing group: Content discovery ---
                if isCompact {
                    Button { toggleCompactLibrary() } label: {
                        Label(
                            showCompactLibrary ? "Hide Library" : "Show Library",
                            systemImage: showCompactLibrary ? "xmark" : "photo.stack"
                        )
                        .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(showCompactLibrary ? "Hide Library" : "Show Library")
                } else {
                    Button { showMetadata = true } label: {
                        Label("Photo Info", systemImage: "info.circle")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .shift])

                    Button { showPresets = true } label: {
                        Label("Presets", systemImage: "square.stack")
                    }

                    Spacer().frame(width: 8)
                }

                // --- Trailing group: Primary action ---
                Button { viewModel.showExportSheet = true } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .tint(.accentColor)

                // --- Trailing group: Fullscreen (promoted on compact) ---
                if isCompact {
                    Button { toggleFullscreen() } label: {
                        Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .keyboardShortcut("f", modifiers: [.command, .control])
                }

                // --- Trailing group: More menu (all layouts) ---
                moreMenu

                // --- Trailing group: Window controls (regular only) ---
                if hSizeClass == .regular || hSizeClass == nil {
                    Button { showInspector.toggle() } label: {
                        Label("Toggle Inspector", systemImage: "sidebar.trailing")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .accessibilityLabel(showInspector ? "Hide Inspector" : "Show Inspector")

                    Button { toggleFullscreen() } label: {
                        Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .keyboardShortcut("f", modifiers: [.command, .control])
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// Compact bar shown at the drawer's minimum detent — quick actions only.
    private var compactActionBar: some View {
        HStack(spacing: 16) {
            Menu {
                Button { showPhotoPicker = true } label: {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }
                Button { showFileImporter = true } label: {
                    Label("Open File", systemImage: "folder")
                }
            } label: {
                Label("Import", systemImage: "photo.badge.plus")
            }

            Spacer()

            Button { toggleCompactLibrary() } label: {
                Label(
                    showCompactLibrary ? "Hide Library" : "Show Library",
                    systemImage: showCompactLibrary ? "xmark" : "photo.stack"
                )
                .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(showCompactLibrary ? "Hide Library" : "Show Library")

            Button { showMetadata = true } label: {
                Label("Photo Info", systemImage: "info.circle")
            }

            Button { showPresets = true } label: {
                Label("Presets", systemImage: "square.stack")
            }

            Button { viewModel.showExportSheet = true } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .tint(.accentColor)

            Button { toggleFullscreen() } label: {
                Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
            }

            moreMenu
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, 16)
    }

    /// Overflow menu for secondary actions on all layouts.
    private var moreMenu: some View {
        Menu {
            if isCompact {
                Button { showMetadata = true } label: {
                    Label("Photo Info", systemImage: "info.circle")
                }

                Button { showPresets = true } label: {
                    Label("Presets", systemImage: "square.stack")
                }

                Divider()
            }

            Button { viewModel.copyCurrentEdits() } label: {
                Label("Copy Edits", systemImage: "doc.on.doc")
            }
            .keyboardShortcut("c", modifiers: .command)

            Button { viewModel.pasteCopiedEdits() } label: {
                Label("Paste Edits", systemImage: "doc.on.clipboard")
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(!viewModel.canPasteEdits)

            Divider()

            Button(role: .destructive) {
                showResetConfirmation = true
            } label: {
                Label("Reset All Edits", systemImage: "arrow.counterclockwise")
            }
            .disabled(!viewModel.document.parameters.hasChanges)
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .confirmationDialog(
            "Reset All Edits",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) {
                HapticEngine.warning()
                viewModel.reset()
            }
        }
    }

    // MARK: - Normal Layout

    @ViewBuilder
    private var editorLayout: some View {
        let canvas = ImageCanvas(
            image: viewModel.processedImage,
            isProcessing: viewModel.isProcessing,
            hqOverlay: viewModel.hqOverlay,
            onOpenPhotoPicker: { showPhotoPicker = true },
            onViewportSettled: { rect, pixelSize in
                viewModel.updateHQViewport(normalizedRect: rect, pixelSize: pixelSize)
            }
        )
        .onDrop(of: [.image, .rawImage], isTargeted: nil, perform: handleDrop)

        #if os(macOS)
        canvas
            .overlay(alignment: .top) {
                actionBar
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .inspector(isPresented: hasImage ? $showInspector : .constant(false)) {
                EditorInspectorView(viewModel: viewModel)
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
                    panel: { EditorInspectorView(viewModel: viewModel) },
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
                    panel: { EditorInspectorView(viewModel: viewModel) },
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
                    EditorInspectorView(viewModel: viewModel)
                        .inspectorColumnWidth(min: 260, ideal: 320, max: 450)
                }
        }
        #endif
    }

    // MARK: - Compact Library Section

    /// Inline carousel rendered inside the drawer body, just above the action
    /// bar. No glass — the drawer itself is on a black surface so the carousel
    /// reads as part of it. The Library toolbar button doubles as the close
    /// affordance via a symbol-replace morph, so no in-carousel close button.
    @ViewBuilder
    private var compactLibrarySectionContent: some View {
        if showCompactLibrary {
            CompactLibrarySection(viewModel: viewModel)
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

    // MARK: - Fullscreen Layout

    private var fullscreenLayout: some View {
        ZStack(alignment: .topTrailing) {
            ImageCanvas(
                image: viewModel.processedImage,
                isProcessing: viewModel.isProcessing,
                hqOverlay: viewModel.hqOverlay,
                onSingleTap: toggleChrome,
                onViewportSettled: { rect, pixelSize in
                    viewModel.updateHQViewport(normalizedRect: rect, pixelSize: pixelSize)
                }
            )
            .onDrop(of: [.image, .rawImage], isTargeted: nil, perform: handleDrop)

            if chromeVisible {
                Button { toggleFullscreen() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .glassEffect(in: .circle)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Exit Fullscreen")
                .padding()
                .transition(.opacity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: chromeVisible)
        .statusBarHidden(true)
    }

    // MARK: - Chrome

    private func toggleFullscreen() {
        if reduceMotion {
            isFullscreen.toggle()
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                isFullscreen.toggle()
            }
        }
        if isFullscreen {
            scheduleChromeHide()
        } else {
            chromeHolder.cancel()
            chromeVisible = true
        }
    }

    private func toggleChrome() {
        chromeHolder.cancel()
        if reduceMotion {
            chromeVisible.toggle()
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                chromeVisible.toggle()
            }
        }
        if chromeVisible && isFullscreen {
            scheduleChromeHide()
        }
    }

    private func scheduleChromeHide() {
        chromeHolder.cancel()
        guard !reduceMotion else { return }
        chromeHolder.replace {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            guard isFullscreen else { return }
            if reduceMotion {
                chromeVisible = false
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    chromeVisible = false
                }
            }
        }
    }

    // MARK: - Drop

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        let imageTypes: [UTType] = Self.supportedImageTypes
        guard let matchedType = imageTypes.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else {
            return false
        }

        provider.loadFileRepresentation(forTypeIdentifier: matchedType.identifier) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                viewModel.loadImage(from: url)
            }
        }
        return true
    }

    private static let supportedImageTypes: [UTType] = [
        .image, .rawImage, .heic, .heif, .tiff, .bmp, .png, .jpeg,
    ]
}

// MARK: - Bottom Drawer (Portrait Compact)

/// Edge-to-edge bottom panel with no glass container.
/// At the minimum detent it collapses to a compact action bar.
/// The image receives subtle bottom corner rounding and a gap from the panel.
///
/// Drag uses `@State` (not `@GestureState`) so the live position commits to a
/// single source of truth during the drag — `withAnimation` in `.onEnded`
/// then animates from the released position to the target detent without the
/// one-frame snap-back that `@GestureState` causes when it resets to its
/// initial value before the animation registers.
///
/// The drawer's visible body is pinned at the maximum detent height and
/// translated via `.offset(y:)` during drag, rather than resized with
/// `.frame(height:)`. Resizing the frame every drag event would re-invoke
/// layout on the entire ~15-slider subtree at 120 Hz; offset is applied
/// post-layout at the compositor level and skips layout entirely. Only a
/// lightweight `Color.clear` spacer changes size to shrink the canvas area.
private struct BottomDrawerContainer<ActionBar: View, CompactBar: View, LibrarySection: View, Panel: View, Canvas: View>: View {

    let libraryOpen: Bool
    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let compactBar: () -> CompactBar
    @ViewBuilder let librarySection: () -> LibrarySection
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.displayCornerRadius) private var screenRadius
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ScaledMetric(relativeTo: .body) private var handleWidth: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var handleThickness: CGFloat = 5
    @ScaledMetric(relativeTo: .body) private var handleHitArea: CGFloat = 28

    /// Currently displayed fraction of the geometry height. Mutated live
    /// during drag and animated on release.
    @State private var fraction: CGFloat = 0.28
    /// The fraction at the moment the drag started, used by the settle logic
    /// to apply directional bias.
    @State private var dragStartFraction: CGFloat?
    /// The last settled detent. Drives the compact-bar swap so it doesn't
    /// flicker mid-drag near the minimum.
    @State private var settledDetent: CGFloat = 0.28
    /// Settled detent at the moment the library started to open, so that
    /// closing the library can restore the drawer to where it was rather
    /// than stranding it at the forced library-open minimum.
    @State private var preLibraryDetent: CGFloat?
    /// Container height cached from `onGeometryChange`. Updated only when
    /// the actual geometry changes (rotation, size class flip), never on
    /// drag-induced body re-evaluation — that is the whole point of using
    /// `onGeometryChange` over `GeometryReader` here.
    @State private var containerHeight: CGFloat = 0
    @State private var safeBottomInset: CGFloat = 0

    private static var detents: [CGFloat] { [0.12, 0.28, 0.50, 0.68] }
    private static var rubberBandLimit: CGFloat { 0.04 }
    /// When the library opens, ensure the drawer is at least this tall so the
    /// carousel has visible breathing room.
    private static var libraryOpenMinDetent: CGFloat { 0.28 }

    private let imageDrawerGap: CGFloat = 4

    /// Subtle corner radius for the bottom of the image, proportional to
    /// the actual display corner radius.
    private var imageCornerRadius: CGFloat {
        min(max(screenRadius * 0.22, 6), 14)
    }

    private var isMinimumDetent: Bool {
        settledDetent <= (Self.detents.first ?? 0) + 0.001
    }

    /// Extra fraction used for the drawer's internal fixed height so that
    /// rubber-band overshoot past the maximum detent still has layout room
    /// to render without popping.
    private static var layoutHeadroom: CGFloat { rubberBandLimit }

    var body: some View {
        let bottomPadding = max(safeBottomInset, 8)
        let layoutFraction = min(1.0, (Self.detents.last ?? 1.0) + Self.layoutHeadroom)
        let layoutHeight = containerHeight * layoutFraction
        let visibleHeight = max(0, containerHeight * fraction)
        let hiddenAmount = max(0, layoutHeight - visibleHeight)

        VStack(spacing: 0) {
            canvas()
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: imageCornerRadius,
                        bottomTrailingRadius: imageCornerRadius,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                )
                .padding(.bottom, imageDrawerGap)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Lightweight spacer that reserves the visible portion of the
            // drawer. Only this `Color.clear` frame resizes during drag;
            // the drawer itself lives in an overlay at a fixed height.
            Color.clear
                .frame(height: visibleHeight + bottomPadding)
        }
        .overlay(alignment: .bottom) {
            drawerSubtree(bottomPadding: bottomPadding, geoHeight: containerHeight)
                .frame(height: layoutHeight, alignment: .top)
                .frame(maxWidth: .infinity)
                .padding(.bottom, bottomPadding)
                .background(Color.black)
                .offset(y: hiddenAmount)
        }
        .background(Color.black)
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newValue in
            containerHeight = newValue
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { newValue in
            safeBottomInset = newValue
        }
        // Smooths initial mount (0 → real values on first onGeometryChange
        // fire) and any spurious safe-area / container republishes the
        // layout cascade may emit during drag. `fraction` is not in this
        // value, so drag-induced fraction changes stay instantaneous.
        .animation(.smooth, value: containerHeight + safeBottomInset)
        .onChange(of: libraryOpen) { _, isOpen in
            if isOpen {
                // Only auto-expand if the drawer is below the library's
                // comfortable minimum. Remember the current settled
                // detent so we can restore it on close.
                guard fraction < Self.libraryOpenMinDetent else { return }
                preLibraryDetent = settledDetent
                let target = Self.libraryOpenMinDetent
                settledDetent = target
                withAnimation(reduceMotion ? nil : DrawerAnimation.libraryOpen) {
                    fraction = target
                }
            } else if let previous = preLibraryDetent {
                // Only restore if the drawer hasn't been manually moved
                // past the library-open minimum since auto-expand.
                let snappedToLibraryMin = abs(fraction - Self.libraryOpenMinDetent) < 0.001
                preLibraryDetent = nil
                guard snappedToLibraryMin, previous < Self.libraryOpenMinDetent else { return }
                settledDetent = previous
                withAnimation(reduceMotion ? nil : DrawerAnimation.libraryOpen) {
                    fraction = previous
                }
            }
        }
    }

    /// The drawer's visible body. Laid out once at the maximum drawer height
    /// and translated via the parent's `.offset(y:)`, so drag events don't
    /// re-invoke layout on the slider subtree.
    @ViewBuilder
    private func drawerSubtree(bottomPadding: CGFloat, geoHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            dragHandle(geoHeight: geoHeight)

            // Carousel (when open) sits inside the drawer above the action
            // bar. The drawer's black surface is the backdrop — no glass
            // needed.
            librarySection()
                .padding(.horizontal, 12)

            Group {
                if isMinimumDetent {
                    compactBar()
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 0) {
                        actionBar()
                        Divider().opacity(0.3)
                        panel()
                            .clipShape(Rectangle())
                            .frame(maxHeight: .infinity)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isMinimumDetent)
        }
    }

    private func dragHandle(geoHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.primary.opacity(0.4))
                .frame(width: handleWidth, height: handleThickness)
                .padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity)
        .frame(height: handleHitArea)
        .contentShape(Rectangle())
        .accessibilityLabel("Panel resize handle")
        .accessibilityHint("Drag up or down to resize the panel")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let baseline = dragStartFraction ?? fraction
                    if dragStartFraction == nil { dragStartFraction = baseline }
                    let delta = -value.translation.height / geoHeight
                    // Disable implicit animations during drag so any ambient
                    // `.animation(value:)` in the tree can't interpolate the
                    // per-frame fraction update into visible stutter.
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) {
                        fraction = clamped(baseline + delta)
                    }
                }
                .onEnded { value in
                    let baseline = dragStartFraction ?? fraction
                    let velocity = -value.velocity.height / geoHeight
                    let target = DrawerMath.settleTarget(
                        position: fraction,
                        velocity: velocity,
                        startPosition: baseline,
                        detents: Self.detents
                    )
                    dragStartFraction = nil
                    HapticEngine.snap()
                    settledDetent = target
                    // A manual drag invalidates the library-open restore
                    // target — the user has chosen their own resting place.
                    preLibraryDetent = nil
                    withAnimation(reduceMotion ? nil : DrawerAnimation.dragRelease) {
                        fraction = target
                    }
                }
        )
    }

    /// Apply rubber-band resistance outside the legal range.
    private func clamped(_ raw: CGFloat) -> CGFloat {
        let lo = Self.detents.first ?? 0
        let hi = Self.detents.last ?? 1
        if raw < lo {
            return lo - DrawerMath.rubberBand(lo - raw, limit: Self.rubberBandLimit)
        } else if raw > hi {
            return hi + DrawerMath.rubberBand(raw - hi, limit: Self.rubberBandLimit)
        }
        return raw
    }
}

// MARK: - Side Drawer (Landscape Compact)

/// Side drawer for landscape. All corners use explicit 24pt since neither
/// edge is flush with the device screen corners.
///
/// Same drag-state pattern as `BottomDrawerContainer`: live `@State` fraction
/// committed during `.onChanged` so the release animation has no snap-back.
private struct SideDrawerContainer<ActionBar: View, LibrarySection: View, Panel: View, Canvas: View>: View {

    let libraryOpen: Bool
    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let librarySection: () -> LibrarySection
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ScaledMetric(relativeTo: .body) private var handleLength: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var handleThickness: CGFloat = 5
    @ScaledMetric(relativeTo: .body) private var handleHitArea: CGFloat = 44

    @State private var fraction: CGFloat = 0.28
    @State private var dragStartFraction: CGFloat?
    /// Container width cached from `onGeometryChange`. Updated only when
    /// geometry actually changes, not on drag-induced body re-evaluation.
    @State private var containerWidth: CGFloat = 0
    @State private var safeBottomInset: CGFloat = 0

    private static var detents: [CGFloat] { [0.10, 0.28, 0.36] }
    private static var rubberBandLimit: CGFloat { 0.04 }
    private static var libraryOpenMinDetent: CGFloat { 0.28 }

    private let inset: CGFloat = 8
    private let cornerRadius: CGFloat = 24

    private let sideShape = UnevenRoundedRectangle(
        topLeadingRadius: 24, bottomLeadingRadius: 24,
        bottomTrailingRadius: 0, topTrailingRadius: 0,
        style: .continuous
    )

    /// Extra fraction added to the drawer's internal fixed width so that
    /// rubber-band overshoot past the maximum detent has room to render.
    private static var layoutHeadroom: CGFloat { rubberBandLimit }

    var body: some View {
        let layoutFraction = min(1.0, (Self.detents.last ?? 1.0) + Self.layoutHeadroom)
        let layoutWidth = containerWidth * layoutFraction
        let visibleWidth = max(0, containerWidth * fraction)
        let hiddenAmount = max(0, layoutWidth - visibleWidth)

        HStack(spacing: 0) {
            canvas()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Reserves on-screen space for the drawer. Only this spacer's
            // width changes during drag; the drawer itself stays at
            // `layoutWidth` so its glass shape never recomposites.
            Color.clear
                .frame(width: visibleWidth)
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                sideHandle(geoWidth: containerWidth)

                VStack(spacing: 0) {
                    actionBar()
                    Divider().opacity(0.3)
                    // Carousel sits inside the drawer above the panel
                    // when open, on the drawer's own surface — no extra
                    // glass.
                    librarySection()
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                    panel()
                        .padding(.bottom, max(safeBottomInset, 16))
                        .clipShape(Rectangle())
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: layoutWidth)
            .frame(maxHeight: .infinity)
            .clipShape(sideShape)
            .glassEffect(in: sideShape)
            .padding(.vertical, inset)
            .padding(.trailing, inset)
            .offset(x: hiddenAmount)
        }
        .ignoresSafeArea(.container, edges: .trailing)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newValue in
            containerWidth = newValue
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { newValue in
            safeBottomInset = newValue
        }
        .animation(.smooth, value: containerWidth + safeBottomInset)
        .onChange(of: libraryOpen) { _, isOpen in
            guard isOpen, fraction < Self.libraryOpenMinDetent else { return }
            let target = Self.libraryOpenMinDetent
            withAnimation(reduceMotion ? nil : DrawerAnimation.libraryOpen) {
                fraction = target
            }
        }
    }

    private func sideHandle(geoWidth: CGFloat) -> some View {
        VStack {
            Capsule()
                .fill(.primary.opacity(0.4))
                .frame(width: handleThickness, height: handleLength)
        }
        .frame(width: handleHitArea)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel("Panel resize handle")
        .accessibilityHint("Drag left or right to resize the panel")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let baseline = dragStartFraction ?? fraction
                    if dragStartFraction == nil { dragStartFraction = baseline }
                    let delta = -value.translation.width / geoWidth
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) {
                        fraction = clamped(baseline + delta)
                    }
                }
                .onEnded { value in
                    let baseline = dragStartFraction ?? fraction
                    let velocity = -value.velocity.width / geoWidth
                    let target = DrawerMath.settleTarget(
                        position: fraction,
                        velocity: velocity,
                        startPosition: baseline,
                        detents: Self.detents
                    )
                    dragStartFraction = nil
                    HapticEngine.snap()
                    withAnimation(reduceMotion ? nil : DrawerAnimation.dragRelease) {
                        fraction = target
                    }
                }
        )
    }

    private func clamped(_ raw: CGFloat) -> CGFloat {
        let lo = Self.detents.first ?? 0
        let hi = Self.detents.last ?? 1
        if raw < lo {
            return lo - DrawerMath.rubberBand(lo - raw, limit: Self.rubberBandLimit)
        } else if raw > hi {
            return hi + DrawerMath.rubberBand(raw - hi, limit: Self.rubberBandLimit)
        }
        return raw
    }
}

// Drawer math (`rubberBand`, `nearestDetent`) lives in `DrawerMath` so the
// bottom and side drawers share one tested implementation.

// MARK: - Export sheet content

/// Hosts the `ExportPresenter` for the lifetime of a single sheet
/// presentation.
///
/// The presenter is constructed once in `init` and stored in `@State`, so it
/// survives the parent's body recomputations but resets every time the sheet
/// is re-presented. The presenter's `previewImage` is kept in sync with
/// `viewModel.processedImage` by a small `onChange` bridge — the presenter
/// itself has no dependency on `EditorViewModel`.
private struct ExportSheetContent: View {

    @Bindable var viewModel: EditorViewModel
    @State private var presenter: ExportPresenter

    init(viewModel: EditorViewModel) {
        self.viewModel = viewModel
        self._presenter = State(
            wrappedValue: Self.makePresenter(viewModel: viewModel)
        )
    }

    var body: some View {
        ExportScreen(presenter: presenter)
            .onAppear {
                presenter.previewImage = viewModel.processedImage
            }
            .onChange(of: viewModel.processedImage) { _, newValue in
                presenter.previewImage = newValue
            }
    }

    private static func makePresenter(viewModel: EditorViewModel) -> ExportPresenter {
        ExportPresenter(
            settings: viewModel.exportSettings,
            capabilities: ExportCapabilities(
                hasRAWSource: viewModel.document.capabilities.hasRAWSource
            ),
            service: ExportService(pipeline: viewModel.pipeline),
            requestProvider: { [weak viewModel] currentSettings in
                guard let viewModel,
                      let originalImage = viewModel.document.originalImage
                else { return nil }
                return ExportRequest(
                    image: originalImage,
                    rawData: viewModel.document.rawData,
                    snapshot: viewModel.document.photoEdit.snapshot,
                    metadata: viewModel.document.sourceMetadata,
                    settings: currentSettings,
                    baseName: viewModel.exportBaseName
                )
            },
            persistSettings: { [weak viewModel] settings in
                Task { @MainActor in
                    viewModel?.exportSettings = settings
                    settings.saveToDefaults()
                }
            }
        )
    }
}

// MARK: - Presets sheet content

/// Hosts the `PresetsPresenter` for the lifetime of a single sheet
/// presentation. The presenter wraps a `PresetService` (live disk-backed
/// store) and forwards applied presets back into the view model via
/// `applyPreset`. Save snapshots the current `photoEdit` at the moment
/// of tap.
private struct PresetsSheetContent: View {

    @Bindable var viewModel: EditorViewModel
    @State private var presenter: PresetsPresenter

    init(viewModel: EditorViewModel) {
        self.viewModel = viewModel
        self._presenter = State(
            wrappedValue: Self.makePresenter(viewModel: viewModel)
        )
    }

    var body: some View {
        PresetsScreen(presenter: presenter)
    }

    private static func makePresenter(viewModel: EditorViewModel) -> PresetsPresenter {
        PresetsPresenter(
            service: PresetService(),
            transferProvider: { [weak viewModel] in
                guard let viewModel else { return nil }
                return PhotoEditTransfer(edit: viewModel.document.photoEdit)
            },
            onApply: { [weak viewModel] transfer in
                viewModel?.applyTransfer(transfer)
            }
        )
    }
}

// MARK: - Compact Library section

/// Hosts the `LibraryPresenter` for the drawer's inline photo carousel.
///
/// The presenter is stored in `@State` so it survives the parent's body
/// recomputations while the drawer is open. It delegates asset loading
/// back to the view model via the injected `onSelect` handler — during
/// the strangler-fig migration the pipeline side of that work still
/// lives on `EditorViewModel.selectAsset`.
private struct CompactLibrarySection: View {

    @Bindable var viewModel: EditorViewModel
    @State private var presenter: LibraryPresenter

    init(viewModel: EditorViewModel) {
        self.viewModel = viewModel
        self._presenter = State(
            wrappedValue: Self.makePresenter(viewModel: viewModel)
        )
    }

    var body: some View {
        PhotoCarouselView(
            library: presenter.library,
            activePhotoID: viewModel.activePhotoID,
            editedPhotoIDs: viewModel.editedPhotoIDs,
            onSelect: { asset in
                Task { await presenter.onSelectAsset(asset) }
            }
        )
    }

    private static func makePresenter(viewModel: EditorViewModel) -> LibraryPresenter {
        LibraryPresenter(
            library: viewModel.library,
            onSelect: { [weak viewModel] asset in
                await viewModel?.selectAsset(asset)
            }
        )
    }
}
