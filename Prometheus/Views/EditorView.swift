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
            ExportSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $showMetadata) {
            PhotoMetadataSheet(asset: viewModel.document.asset)
        }
        .sheet(isPresented: $showPresets) {
            PresetLibrarySheet(viewModel: viewModel)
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
                .disabled(!viewModel.canUndo)

                Button { viewModel.redo() } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!viewModel.canRedo)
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
            PhotoCarouselView(
                library: viewModel.library,
                activePhotoID: viewModel.activePhotoID,
                editedPhotoIDs: viewModel.editedPhotoIDs,
                onSelect: { asset in
                    Task { await viewModel.selectAsset(asset) }
                }
            )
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

    var body: some View {
        GeometryReader { geo in
            let panelHeight = geo.size.height * fraction
            let safeBottom = geo.safeAreaInsets.bottom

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

                VStack(spacing: 0) {
                    dragHandle(geoHeight: geo.size.height)

                    // Carousel (when open) sits inside the drawer above the
                    // action bar. The drawer's black surface is the backdrop —
                    // no glass needed.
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
                .frame(height: panelHeight)
                .frame(maxWidth: .infinity)
                .padding(.bottom, max(safeBottom, 8))
            }
            .background(Color.black)
            .ignoresSafeArea(.container, edges: .bottom)
            .onChange(of: libraryOpen) { _, isOpen in
                guard isOpen, fraction < Self.libraryOpenMinDetent else { return }
                let target = Self.libraryOpenMinDetent
                settledDetent = target
                if reduceMotion {
                    fraction = target
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        fraction = target
                    }
                }
            }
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
                    fraction = clamped(baseline + delta)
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
                    if reduceMotion {
                        fraction = target
                    } else {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                            fraction = target
                        }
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

    var body: some View {
        GeometryReader { geo in
            let panelWidth = geo.size.width * fraction

            HStack(spacing: 0) {
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 0) {
                    sideHandle(geoWidth: geo.size.width)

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
                            .padding(.bottom, max(geo.safeAreaInsets.bottom, 16))
                            .clipShape(Rectangle())
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: panelWidth)
                .frame(maxHeight: .infinity)
                .clipShape(sideShape)
                .glassEffect(in: sideShape)
                .padding(.vertical, inset)
                .padding(.trailing, inset)
            }
            .ignoresSafeArea(.container, edges: .trailing)
            .onChange(of: libraryOpen) { _, isOpen in
                guard isOpen, fraction < Self.libraryOpenMinDetent else { return }
                let target = Self.libraryOpenMinDetent
                if reduceMotion {
                    fraction = target
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        fraction = target
                    }
                }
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
                    fraction = clamped(baseline + delta)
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
                    if reduceMotion {
                        fraction = target
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            fraction = target
                        }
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
