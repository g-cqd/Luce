import SwiftUI

/// Tabbed adjustment controls used inside both the bottom drawer and.
///
/// side panel. Bindings are produced by `AdjustmentPresenter` which
/// owns the routing into `EditorSession` and `UndoController` — this
/// view is therefore unaware of the pipeline / undo machinery.
///
/// Composes the per-category section views under
/// `Features/Editor/Adjustments/` — this file stays a thin shell that
/// owns tab selection, capability-driven category visibility, and the
/// cross-fade transition between sections. Visual arrangement of the
/// tab bar above the selected section (and the section's inner
/// padding) is delegated to the ambient `AdjustmentPanelStyle`.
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
        cats.append(contentsOf: [.light, .color, .effects, .optics, .film])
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
        }
    }
}
