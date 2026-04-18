import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Holds a cancellable `Task` without participating in SwiftUI's value comparison,
/// avoiding spurious view updates when the task reference changes.
private final class TaskHolder {
    var task: Task<Void, Never>? {
        willSet { task?.cancel() }
    }

    func cancel() { task?.cancel() }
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
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showMetadata = false
    @State private var showPresets = false
    @State private var showResetConfirmation = false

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
        .ignoresSafeArea()
        .toolbar(isFullscreen ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if isFullscreen {
                ToolbarItem(placement: .primaryAction) {
                    Button { toggleFullscreen() } label: {
                        Label("Exit Fullscreen", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                }
            }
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
            selection: $viewModel.selectedPhotoItem,
            matching: .images
        )
        .onChange(of: viewModel.selectedPhotoItem) {
            if let item = viewModel.selectedPhotoItem {
                Task { await viewModel.loadImage(from: item) }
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
        .onDisappear { chromeHolder.cancel() }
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
                    Label("Import", systemImage: "plus")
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
                if !isCompact {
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
                Label("Import", systemImage: "plus")
            }

            Spacer()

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
            onOpenPhotoPicker: { showPhotoPicker = true }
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
                    actionBar: { actionBar },
                    compactBar: { compactActionBar },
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
            }
        } else if isCompactLandscape {
            if hasImage {
                SideDrawerContainer(
                    actionBar: { actionBar },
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

    // MARK: - Fullscreen Layout

    private var fullscreenLayout: some View {
        ZStack(alignment: .topTrailing) {
            ImageCanvas(
                image: viewModel.processedImage,
                isProcessing: viewModel.isProcessing,
                onSingleTap: toggleChrome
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
        chromeHolder.task = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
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
private struct BottomDrawerContainer<ActionBar: View, CompactBar: View, Panel: View, Canvas: View>: View {

    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let compactBar: () -> CompactBar
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.displayCornerRadius) private var screenRadius
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ScaledMetric(relativeTo: .body) private var handleWidth: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var handleThickness: CGFloat = 5
    @ScaledMetric(relativeTo: .body) private var handleHitArea: CGFloat = 32

    @State private var panelFraction: CGFloat = 0.28
    @GestureState private var dragOffset: CGFloat = 0

    private static var detents: [CGFloat] { [0.12, 0.28, 0.50, 0.68] }

    private let imageDrawerGap: CGFloat = 6

    /// Subtle corner radius for the bottom of the image, proportional to
    /// the actual display corner radius.
    private var imageCornerRadius: CGFloat {
        min(max(screenRadius * 0.22, 6), 14)
    }

    private var isMinimumDetent: Bool {
        panelFraction <= Self.detents.first! + 0.01
    }

    private var effectiveFraction: CGFloat {
        let raw = panelFraction - dragOffset
        let lo = Self.detents.first ?? 0.12
        let hi = Self.detents.last ?? 0.68
        if raw < lo {
            return lo - rubberBand(lo - raw, limit: 0.04)
        } else if raw > hi {
            return hi + rubberBand(raw - hi, limit: 0.04)
        }
        return raw
    }

    var body: some View {
        GeometryReader { geo in
            let panelHeight = geo.size.height * effectiveFraction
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

                    Group {
                        if isMinimumDetent {
                            compactBar()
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
            .onChange(of: nearestDetent(to: effectiveFraction, detents: Self.detents)) { oldDetent, newDetent in
                guard dragOffset != 0, oldDetent != newDetent else { return }
                HapticEngine.tick()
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
            DragGesture(minimumDistance: 4)
                .updating($dragOffset) { value, state, _ in
                    state = value.translation.height / geoHeight
                }
                .onEnded { value in
                    let projected = panelFraction - value.predictedEndTranslation.height / geoHeight
                    let target = nearestDetent(to: projected, detents: Self.detents)
                    HapticEngine.snap()
                    if reduceMotion {
                        panelFraction = target
                    } else {
                        withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.82)) {
                            panelFraction = target
                        }
                    }
                }
        )
    }
}

// MARK: - Side Drawer (Landscape Compact)

/// Side drawer for landscape. All corners use explicit 24pt since neither
/// edge is flush with the device screen corners.
private struct SideDrawerContainer<ActionBar: View, Panel: View, Canvas: View>: View {

    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ScaledMetric(relativeTo: .body) private var handleLength: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var handleThickness: CGFloat = 5
    @ScaledMetric(relativeTo: .body) private var handleHitArea: CGFloat = 44

    @State private var panelFraction: CGFloat = 0.28
    @GestureState private var dragOffset: CGFloat = 0

    private static var detents: [CGFloat] { [0.10, 0.28, 0.36] }

    private let inset: CGFloat = 8
    private let cornerRadius: CGFloat = 24

    private let sideShape = UnevenRoundedRectangle(
        topLeadingRadius: 24, bottomLeadingRadius: 24,
        bottomTrailingRadius: 0, topTrailingRadius: 0,
        style: .continuous
    )

    private var effectiveFraction: CGFloat {
        let raw = panelFraction + dragOffset
        let lo = Self.detents.first ?? 0.10
        let hi = Self.detents.last ?? 0.36
        if raw < lo {
            return lo - rubberBand(lo - raw, limit: 0.04)
        } else if raw > hi {
            return hi + rubberBand(raw - hi, limit: 0.04)
        }
        return raw
    }

    var body: some View {
        GeometryReader { geo in
            let panelWidth = geo.size.width * effectiveFraction

            HStack(spacing: 0) {
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 0) {
                    sideHandle(geoWidth: geo.size.width)

                    VStack(spacing: 0) {
                        actionBar()
                        Divider().opacity(0.3)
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
            .animation(reduceMotion ? nil : .interactiveSpring(response: 0.2, dampingFraction: 0.86), value: effectiveFraction)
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
            DragGesture(minimumDistance: 4)
                .updating($dragOffset) { value, state, _ in
                    state = -value.translation.width / geoWidth
                }
                .onEnded { value in
                    let projected = panelFraction + (-value.predictedEndTranslation.width / geoWidth)
                    let target = nearestDetent(to: projected, detents: Self.detents)
                    HapticEngine.snap()
                    if reduceMotion {
                        panelFraction = target
                    } else {
                        withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.86)) {
                            panelFraction = target
                        }
                    }
                }
        )
    }
}

// MARK: - Helpers

/// Rubber-band: diminishing overshoot capped at `limit`.
private func rubberBand(_ distance: CGFloat, limit: CGFloat) -> CGFloat {
    (1.0 - 1.0 / (distance / limit + 1.0)) * limit
}

private func nearestDetent(to value: CGFloat, detents: [CGFloat]) -> CGFloat {
    detents.min(by: { abs($0 - value) < abs($1 - value) }) ?? value
}
