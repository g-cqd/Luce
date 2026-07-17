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
        var cats: [AdjustmentCategory] = []
        if document.capabilities.supportsRAWDevelopment {
            cats.append(.raw)
        }
        cats.append(contentsOf: [.light, .color, .effects, .optics, .film, .depth, .frames])
        return cats
    }

    var body: some View {
        let configuration = AdjustmentPanelStyleConfiguration(
            tabBar: AnyView(
                CategoryTabBar(
                    categories: visibleCategories,
                    selection: $selectedCategory
                )
            ),
            section: AnyView(
                selectedSection
                    .id(selectedCategory)
                    .transition(.opacity)
            )
        )
        return AnyView(style.makeBody(configuration: configuration))
            .animation(.easeInOut(duration: 0.15), value: selectedCategory)
            .onChange(of: document.capabilities.supportsRAWDevelopment) { _, supportsRAW in
                if !supportsRAW && selectedCategory == .raw {
                    selectedCategory = .light
                }
            }
    }

    @ViewBuilder
    private var selectedSection: some View {
        switch selectedCategory {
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
