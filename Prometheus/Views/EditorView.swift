import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {

    @Bindable var viewModel: EditorViewModel
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass

    @State private var isFullscreen = false
    @State private var showInspector = true
    @State private var chromeVisible = true
    @State private var chromeTask: Task<Void, Never>?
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
        .onDisappear { chromeTask?.cancel() }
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

    private var actionBar: some View {
        HStack(spacing: 16) {
            Button { showPhotoPicker = true } label: {
                Label("Photo Library", systemImage: "photo.on.rectangle")
            }

            Button { showFileImporter = true } label: {
                Label("Open File", systemImage: "folder")
            }
            .keyboardShortcut("o", modifiers: .command)

            if hasImage {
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

                Button { showResetConfirmation = true } label: {
                    Label("Reset All Edits", systemImage: "arrow.counterclockwise")
                }
                .disabled(!viewModel.document.parameters.hasChanges)
                .confirmationDialog(
                    "Reset All Edits",
                    isPresented: $showResetConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Reset", role: .destructive) { viewModel.reset() }
                }
            }

            Spacer()

            if hasImage {
                Button { showMetadata = true } label: {
                    Label("Photo Info", systemImage: "info.circle")
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Button { showPresets = true } label: {
                    Label("Presets", systemImage: "square.stack")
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

                Button { viewModel.showExportSheet = true } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                if hSizeClass == .regular || hSizeClass == nil {
                    Button { showInspector.toggle() } label: {
                        Label("Toggle Inspector", systemImage: "sidebar.trailing")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                }

                Button { toggleFullscreen() } label: {
                    Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .keyboardShortcut("f", modifiers: [.command, .control])
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Normal Layout

    @ViewBuilder
    private var editorLayout: some View {
        let canvas = ImageCanvas(
            image: viewModel.processedImage,
            isProcessing: viewModel.isProcessing
        )
        .onDrop(of: [.image, .rawImage], isTargeted: nil, perform: handleDrop)

        #if os(macOS)
        ZStack(alignment: .top) {
            canvas
                .inspector(isPresented: hasImage ? $showInspector : .constant(false)) {
                    EditorInspectorView(viewModel: viewModel)
                        .inspectorColumnWidth(min: 260, ideal: 320, max: 450)
                }

            actionBar
                .glassEffect(in: .capsule)
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
        #else
        if isCompactPortrait {
            BottomDrawerContainer(
                actionBar: { actionBar },
                panel: { if hasImage { EditorInspectorView(viewModel: viewModel) } },
                canvas: { canvas }
            )
        } else if isCompactLandscape {
            SideDrawerContainer(
                actionBar: { actionBar },
                panel: { if hasImage { EditorInspectorView(viewModel: viewModel) } },
                canvas: { canvas }
            )
        } else {
            ZStack(alignment: .top) {
                canvas
                    .inspector(isPresented: hasImage ? $showInspector : .constant(false)) {
                        EditorInspectorView(viewModel: viewModel)
                            .inspectorColumnWidth(min: 260, ideal: 320, max: 450)
                    }

                actionBar
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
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
                        .padding(10)
                        .glassEffect(in: .circle)
                }
                .buttonStyle(.plain)
                .padding()
                .transition(.opacity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
        .statusBarHidden(true)
    }

    // MARK: - Chrome

    private func toggleFullscreen() {
        withAnimation(.easeInOut(duration: 0.25)) {
            isFullscreen.toggle()
        }
        if isFullscreen {
            scheduleChromeHide()
        } else {
            chromeTask?.cancel()
            chromeVisible = true
        }
    }

    private func toggleChrome() {
        chromeTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            chromeVisible.toggle()
        }
        if chromeVisible && isFullscreen {
            scheduleChromeHide()
        }
    }

    private func scheduleChromeHide() {
        chromeTask?.cancel()
        chromeTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard isFullscreen else { return }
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

/// Always-visible glass drawer. Drag handle restricted to top 32pt.
/// Bottom corners match the device display corner radius minus the inset.
private struct BottomDrawerContainer<ActionBar: View, Panel: View, Canvas: View>: View {

    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.displayCornerRadius) private var screenRadius

    @State private var panelFraction: CGFloat = 0.12
    @GestureState private var dragOffset: CGFloat = 0

    private static var detents: [CGFloat] { [0.10, 0.30, 0.50, 0.72] }

    private let inset: CGFloat = 8
    private let topRadius: CGFloat = 24

    private var bottomRadius: CGFloat {
        max(screenRadius - inset, 0)
    }

    private var effectiveFraction: CGFloat {
        clamp(panelFraction - dragOffset, min: Self.detents.first ?? 0.10, max: Self.detents.last ?? 0.72)
    }

    private var drawerShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topRadius,
            bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: bottomRadius,
            topTrailingRadius: topRadius,
            style: .continuous
        )
    }

    var body: some View {
        GeometryReader { geo in
            let panelHeight = geo.size.height * effectiveFraction

            ZStack(alignment: .bottom) {
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 0) {
                    dragHandle(geoHeight: geo.size.height)

                    actionBar()
                    Divider().opacity(0.3)

                    ScrollView {
                        panel()
                            .padding(.bottom, max(geo.safeAreaInsets.bottom, 16))
                    }
                    .clipShape(Rectangle())
                    .frame(maxHeight: .infinity)
                }
                .frame(height: panelHeight)
                .frame(maxWidth: .infinity)
                .glassEffect(in: drawerShape)
                .padding(.horizontal, inset)
                .padding(.bottom, inset)
                .ignoresSafeArea(.container, edges: .bottom)
                .animation(.interactiveSpring(response: 0.2, dampingFraction: 0.86), value: effectiveFraction)
            }
        }
    }

    private func dragHandle(geoHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.white.opacity(0.4))
                .frame(width: 38, height: 5)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 4)
                .updating($dragOffset) { value, state, _ in
                    state = value.translation.height / geoHeight
                }
                .onEnded { value in
                    let projected = panelFraction - value.predictedEndTranslation.height / geoHeight
                    withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.86)) {
                        panelFraction = nearestDetent(to: projected, detents: Self.detents)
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

    @State private var panelFraction: CGFloat = 0.34
    @GestureState private var dragOffset: CGFloat = 0

    private static var detents: [CGFloat] { [0.12, 0.28, 0.42] }

    private let inset: CGFloat = 8
    private let cornerRadius: CGFloat = 24

    private var effectiveFraction: CGFloat {
        clamp(panelFraction + dragOffset, min: Self.detents.first ?? 0.12, max: Self.detents.last ?? 0.42)
    }

    var body: some View {
        GeometryReader { geo in
            let panelWidth = geo.size.width * effectiveFraction

            ZStack(alignment: .trailing) {
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 0) {
                    sideHandle(geoWidth: geo.size.width)

                    VStack(spacing: 0) {
                        actionBar()
                        Divider().opacity(0.3)
                        ScrollView {
                            panel()
                                .padding(.bottom, 16)
                        }
                        .clipShape(Rectangle())
                        .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: panelWidth)
                .frame(maxHeight: .infinity)
                .glassEffect(in: .rect(cornerRadii: .init(topLeading: cornerRadius, bottomLeading: cornerRadius, bottomTrailing: 0, topTrailing: 0), style: .continuous))
                .padding(.vertical, inset)
                .padding(.trailing, inset)
                .ignoresSafeArea(.container, edges: .trailing)
                .animation(.interactiveSpring(response: 0.2, dampingFraction: 0.86), value: effectiveFraction)
            }
        }
    }

    private func sideHandle(geoWidth: CGFloat) -> some View {
        VStack {
            Capsule()
                .fill(.white.opacity(0.4))
                .frame(width: 5, height: 38)
        }
        .frame(width: 24)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 4)
                .updating($dragOffset) { value, state, _ in
                    state = -value.translation.width / geoWidth
                }
                .onEnded { value in
                    let projected = panelFraction + (-value.predictedEndTranslation.width / geoWidth)
                    withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.86)) {
                        panelFraction = nearestDetent(to: projected, detents: Self.detents)
                    }
                }
        )
    }
}

// MARK: - Helpers

private func clamp(_ value: CGFloat, min lo: CGFloat, max hi: CGFloat) -> CGFloat {
    Swift.min(Swift.max(value, lo), hi)
}

private func nearestDetent(to value: CGFloat, detents: [CGFloat]) -> CGFloat {
    detents.min(by: { abs($0 - value) < abs($1 - value) }) ?? value
}
