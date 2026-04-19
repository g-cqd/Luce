import SwiftUI

/// Tabbed adjustment controls used inside both the bottom drawer and
/// side panel. Bindings are produced by `AdjustmentPresenter` which
/// owns the routing into `EditorSession` and `UndoController` — this
/// view is therefore unaware of the pipeline / undo machinery.
///
/// Composes the per-category section views under
/// `Features/Editor/Adjustments/` — this file stays a thin shell that
/// owns tab selection and the cross-fade transition between sections.
struct AdjustmentPanel: View {

    let adjustments: AdjustmentPresenter

    @State private var selectedCategory: AdjustmentCategory = .light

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
        VStack(spacing: 0) {
            CategoryTabBar(
                categories: visibleCategories,
                selection: $selectedCategory
            )

            selectedSection
                .padding(.horizontal)
                .padding(.top, 12)
                .padding(.bottom, 20)
                .id(selectedCategory)
                .transition(.opacity)
        }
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
