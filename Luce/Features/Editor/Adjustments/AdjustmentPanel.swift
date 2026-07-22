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
    @Environment(\.designTokens) private var tokens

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
        let locked = adjustments.controlsLocked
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
            // Lock the panel when the focused layer is disabled: its edits would
            // silently no-op, so dim it, block interaction, and explain why —
            // the fix (turn the layer on) lives in the mutually-exclusive Layers
            // sheet. `controlsLocked` is the presenter's unit-tested predicate.
            .disabled(locked)
            .opacity(locked ? Double(tokens.opacity.chipMuted) : 1)
            .overlay { lockedHint }
            .animation(.easeInOut(duration: 0.15), value: locked)
    }

    /// Non-interactive banner shown over a locked panel. Rendered on top of the
    /// dimmed controls (so it stays legible) and never intercepts touches — the
    /// panel beneath is already `.disabled`. Empty when the panel is editable.
    @ViewBuilder
    private var lockedHint: some View {
        if adjustments.controlsLocked {
            VStack(spacing: tokens.spacing.s) {
                Image(systemName: "moon.zzz.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                Text("\(adjustments.focusedLayerName) is turned off")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("Turn it back on in Layers to edit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(tokens.spacing.l)
            .background(
                RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .padding(tokens.spacing.l)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "\(adjustments.focusedLayerName) is turned off. Turn it back on in Layers to edit."
            )
            .transition(.opacity)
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
