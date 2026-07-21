import SwiftUI

/// Tabbed adjustment controls hosted in both the bottom drawer and
/// the side panel. Owns tab selection, capability-driven category
/// visibility, and the cross-fade between sections; visual chrome is
/// delegated to `AdjustmentPanelStyle`.
///
/// Bindings come from `AdjustmentPresenter`, which routes writes into
/// `EditorSession` + `UndoController` — this view is unaware of the
/// pipeline and undo machinery.
struct AdjustmentPanel: View {
    let adjustments: AdjustmentPresenter

    @State private var selectedCategory: AdjustmentCategory = .light

    @Environment(\.adjustmentPanelStyle) private var style

    private var document: ImageDocument { adjustments.document }

    private var visibleCategories: [AdjustmentCategory] {
        Self.visibleCategories(
            supportsRAWDevelopment: document.capabilities.supportsRAWDevelopment,
            supportsDepth: adjustments.supportsDepthAdjustments,
            isBaseFocused: adjustments.isBaseFocused
        )
    }

    /// Capability-driven category list. Pure function of the gates so it is
    /// unit-testable without a live view. `.raw` is prepended only for RAW
    /// sources **and only while the base layer is focused** — RAW develop is a
    /// whole-image property of the base (design decision 1), so the tab is hidden
    /// while a higher layer is focused. `.depth` is included only when the source
    /// carries captured depth or the AI-matte fallback is on. `.frames` stays
    /// last.
    static func visibleCategories(
        supportsRAWDevelopment: Bool,
        supportsDepth: Bool,
        isBaseFocused: Bool = true
    ) -> [AdjustmentCategory] {
        var cats: [AdjustmentCategory] = []
        if supportsRAWDevelopment && isBaseFocused {
            cats.append(.raw)
        }
        cats.append(contentsOf: [.light, .color, .effects, .optics, .film])
        if supportsDepth {
            cats.append(.depth)
        }
        cats.append(.frames)
        return cats
    }

    var body: some View {
        return AnyView(style.makeBody(configuration: makeConfiguration()))
            .animation(.easeInOut(duration: 0.15), value: selectedCategory)
            .animation(.easeInOut(duration: 0.15), value: adjustments.focusedLayerID)
            .onChange(of: document.capabilities.supportsRAWDevelopment) { _, supportsRAW in
                if !supportsRAW && selectedCategory == .raw {
                    selectedCategory = .light
                }
            }
            .onChange(of: adjustments.isBaseFocused) { _, isBase in
                // RAW is only offered on the base; if focus moves to a higher
                // layer while the RAW tab is selected, fall back to Light.
                if !isBase && selectedCategory == .raw {
                    selectedCategory = .light
                }
            }
            .onChange(of: document.capabilities.supportsDepth) { _, supportsDepth in
                if !supportsDepth && !adjustments.supportsDepthAdjustments
                    && selectedCategory == .depth
                {
                    selectedCategory = .light
                }
            }
    }

    /// Builds the tabbed panel configuration. In the generic-layer model the
    /// panel is **always** the tabbed view; it simply edits whichever layer is
    /// focused (the base by default) — the `.id(focusedLayerID)` re-mounts the
    /// section when focus moves so the controls reload from the newly-focused
    /// layer's snapshot. Focus selection lives in the layer panel above.
    private func makeConfiguration() -> AdjustmentPanelStyleConfiguration {
        AdjustmentPanelStyleConfiguration(
            tabBar: AnyView(
                CategoryTabBar(
                    categories: visibleCategories,
                    selection: $selectedCategory
                )
            ),
            section: AnyView(
                sectionView(for: selectedCategory)
                    .id("\(adjustments.focusedLayerID?.uuidString ?? "base")-\(selectedCategory.rawValue)")
                    .transition(.opacity)
            )
        )
    }

    @ViewBuilder
    private func sectionView(for category: AdjustmentCategory) -> some View {
        switch category {
            case .raw:
                RAWSection(adjustments: adjustments)
            case .light:
                LightSection(adjustments: adjustments)
            case .color:
                ColorSection(adjustments: adjustments)
            case .effects:
                EffectsSection(adjustments: adjustments)
            case .optics:
                OpticsSection(adjustments: adjustments)
            case .film:
                FilmSection(adjustments: adjustments)
            case .depth:
                DepthSection(adjustments: adjustments)
            case .frames:
                FramesSection(adjustments: adjustments)
        }
    }
}

