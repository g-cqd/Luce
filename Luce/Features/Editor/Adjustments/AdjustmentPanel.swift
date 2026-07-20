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
            supportsDepth: adjustments.supportsDepthAdjustments
        )
    }

    /// Capability-driven category list. Pure function of the two gates so it
    /// is unit-testable without a live view. `.raw` is prepended only for RAW
    /// sources (as before); `.depth` is included only when the source carries
    /// captured depth or the AI-matte fallback is on — otherwise every depth
    /// effect silently no-ops, so the category is hidden. `.frames` stays last.
    static func visibleCategories(
        supportsRAWDevelopment: Bool,
        supportsDepth: Bool
    ) -> [AdjustmentCategory] {
        var cats: [AdjustmentCategory] = []
        if supportsRAWDevelopment {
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
            .onChange(of: document.capabilities.supportsDepth) { _, supportsDepth in
                if !supportsDepth && !adjustments.supportsDepthAdjustments
                    && selectedCategory == .depth
                {
                    selectedCategory = .light
                }
            }
    }

    /// Builds the panel style configuration. In **focused-layer mode** (§5.1)
    /// the tab bar is replaced by a compact header and the section is filtered
    /// to the focused layer's kind; otherwise the panel is byte-for-byte the
    /// pre-Slice-3 tabbed view — the no-regression path when the layer panel is
    /// untouched.
    private func makeConfiguration() -> AdjustmentPanelStyleConfiguration {
        if let focused = adjustments.focusedLayer {
            return AdjustmentPanelStyleConfiguration(
                tabBar: AnyView(
                    FocusedLayerHeader(layer: focused) { adjustments.clearFocus() }
                ),
                section: AnyView(
                    sectionView(for: AdjustmentCategory(effectKind: focused.kind))
                        .id(focused.id)
                        .transition(.opacity)
                )
            )
        }
        return AdjustmentPanelStyleConfiguration(
            tabBar: AnyView(
                CategoryTabBar(
                    categories: visibleCategories,
                    selection: $selectedCategory
                )
            ),
            section: AnyView(
                sectionView(for: selectedCategory)
                    .id(selectedCategory)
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

/// Compact header shown in place of the category tab bar while a layer is
/// focused for editing (§5.1): the layer's kind glyph + name and a Done control
/// that returns the panel to its tabbed mode. Private — its chrome is supplied
/// by the surrounding ``AdjustmentPanelStyle`` (it sits in the tab-bar slot), so
/// it needs no style of its own.
private struct FocusedLayerHeader: View {
    let layer: EffectLayer
    let onDone: () -> Void

    @Environment(\.designTokens) private var tokens

    var body: some View {
        HStack(spacing: tokens.spacing.s) {
            Image(systemName: layer.kind.iconName)
                .font(.headline)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("Editing Layer")
                    .font(.caption2.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                Text(layer.kind.displayName)
                    .font(.subheadline.weight(.semibold))
            }

            Spacer(minLength: tokens.spacing.s)

            Button("Done", action: onDone)
                .font(.subheadline.weight(.medium))
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, tokens.spacing.l)
        .padding(.vertical, tokens.spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Editing \(layer.kind.displayName) layer")
        .accessibilityHint("Adjust this layer, or activate Done to return to all controls")
    }
}
