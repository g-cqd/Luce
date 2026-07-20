import SwiftUI

/// The reorderable effect-layer panel (design §5.2) — the visible surface of the
/// effect-layer system.
///
/// One row per ``EffectLayer`` in execution order: the kind's glyph, its name, a
/// per-layer enable toggle, focus/selection state, and — for non-frame layers — a
/// real per-layer opacity slider and a blend-mode ``Menu`` picker (Slice 4, §5.2)
/// that route through the one-undo-step mutation path. Rows drag-to-reorder
/// (long-press, `.onMove`) with frames pinned last, swipe-to-delete
/// (`.onDelete`), and tap-to-focus (which filters the adjustment panel below to
/// the focused layer's kind, §5.1). A `+` menu adds a new layer from an effect
/// picker grouped by category. Terminal frame layers are composited by the
/// terminal frame stage, so they offer no opacity/blend controls (§4.4).
///
/// Every mutation routes through ``AdjustmentPresenter`` → the document's owned
/// stack, so each reorder / add / remove / toggle is exactly one undo step. This
/// view is otherwise stateless over the stack; the presenter is the single
/// source of truth.
struct LayerStackPanel: View {
    let adjustments: AdjustmentPresenter

    @Environment(\.designTokens) private var tokens
    @Environment(\.haptics) private var haptics

    /// Fixed per-row height so the enclosed `List`'s frame is deterministic
    /// inside the surrounding scroll view (no clipping, no trailing gap). Tall
    /// enough for the two-line row (title + enable on line 1, blend + opacity on
    /// line 2, Slice 4).
    private static let rowHeight: CGFloat = 62
    private static let rowInset: CGFloat = 6
    private static let maxVisibleRows = 6

    private var totalRowHeight: CGFloat { Self.rowHeight + Self.rowInset * 2 }

    private var listHeight: CGFloat {
        CGFloat(min(adjustments.layers.count, Self.maxVisibleRows)) * totalRowHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xs) {
            header

            if adjustments.layers.isEmpty {
                emptyState
            } else {
                layerList
            }
        }
        .padding(.horizontal, tokens.spacing.l)
        .padding(.vertical, tokens.spacing.s)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: tokens.spacing.s) {
            Text("Layers")
                .font(.headline)
            Spacer()
            addMenu
        }
        .accessibilityAddTraits(.isHeader)
    }

    private var addMenu: some View {
        Menu {
            ForEach(pickerCategories, id: \.self) { category in
                Section(category.title) {
                    ForEach(addableKinds(in: category), id: \.self) { kind in
                        Button {
                            adjustments.addLayer(kind: kind)
                            haptics.lightImpact()
                        } label: {
                            Label(kind.displayName, systemImage: kind.iconName)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
        }
        .accessibilityLabel("Add layer")
        .accessibilityHint("Insert a new effect layer")
    }

    // MARK: - Empty state

    private var emptyState: some View {
        Text("No layers yet. Tap + to stack effects — reorder, focus, and toggle them here.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, tokens.spacing.xs)
    }

    // MARK: - List

    private var layerList: some View {
        List {
            ForEach(adjustments.layers) { layer in
                LayerRow(
                    layer: layer,
                    isFocused: adjustments.focusedLayerID == layer.id,
                    rowHeight: Self.rowHeight,
                    onFocus: {
                        adjustments.focus(layer.id)
                        haptics.lightImpact()
                    },
                    isEnabled: Binding(
                        get: { layer.isEnabled },
                        set: { adjustments.setLayerEnabled(layer.id, $0) }
                    ),
                    opacity: adjustments.layerOpacityBinding(for: layer.id),
                    onSetBlendMode: { adjustments.setLayerBlendMode(layer.id, $0) }
                )
                .listRowInsets(
                    EdgeInsets(
                        top: Self.rowInset, leading: 0,
                        bottom: Self.rowInset, trailing: 0)
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .onMove { offsets, destination in
                adjustments.moveLayers(fromOffsets: offsets, toOffset: destination)
                haptics.snap()
            }
            .onDelete { offsets in
                // Swipe delete is single-row, so this is one layer → one undo
                // step. Capture the id before mutating so a shifting index set
                // can't target the wrong row.
                guard let index = offsets.first, adjustments.layers.indices.contains(index)
                else { return }
                adjustments.removeLayer(adjustments.layers[index].id)
                haptics.lightImpact()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(adjustments.layers.count <= Self.maxVisibleRows)
        .frame(height: listHeight)
        .animation(.easeInOut(duration: 0.2), value: adjustments.layers.map(\.id))
    }

    // MARK: - Picker grouping

    /// Categories that own at least one addable kind, in tab order — the
    /// grouping the add menu presents (design §5.2).
    private var pickerCategories: [AdjustmentCategory] {
        var seen: Set<AdjustmentCategory> = []
        var ordered: [AdjustmentCategory] = []
        for kind in adjustments.addableKinds {
            let category = AdjustmentCategory(effectKind: kind)
            if seen.insert(category).inserted { ordered.append(category) }
        }
        return ordered
    }

    private func addableKinds(in category: AdjustmentCategory) -> [EffectKind] {
        adjustments.addableKinds.filter { AdjustmentCategory(effectKind: $0) == category }
    }
}

/// A single layer row. Line 1: glyph · name · enable toggle (the focus target).
/// Line 2 (non-frame layers): a blend-mode ``Menu`` picker and an opacity slider
/// with a live percentage readout — the Slice 4 per-layer compositing controls.
/// Focus/selection is shown with a tinted highlight. Private — its chrome comes
/// from the enclosing ``LayerStackPanel``; it needs no restylable surface.
private struct LayerRow: View {
    let layer: EffectLayer
    let isFocused: Bool
    let rowHeight: CGFloat
    let onFocus: () -> Void
    @Binding var isEnabled: Bool
    @Binding var opacity: Float
    let onSetBlendMode: (BlendMode) -> Void

    @Environment(\.designTokens) private var tokens
    @Environment(\.haptics) private var haptics

    private var opacityPercent: Int { Int((opacity * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xs) {
            titleLine
            // Frames are composited by the terminal frame stage, so they expose
            // no opacity/blend (design §4.4).
            if !layer.kind.isTerminal {
                compositingLine
            }
        }
        .frame(height: rowHeight)
        .padding(.horizontal, tokens.spacing.s)
        .background(
            RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                .fill(.tint.opacity(isFocused ? 0.16 : 0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                .strokeBorder(.tint.opacity(isFocused ? 0.5 : 0), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(layer.kind.displayName)
        .accessibilityValue(isFocused ? "Editing" : "")
        .accessibilityHint("Tap to edit this layer. Swipe to delete. Long-press to reorder.")
    }

    // MARK: - Line 1 — glyph · name · enable

    private var titleLine: some View {
        HStack(spacing: tokens.spacing.m) {
            // Icon + name is one focus button (tap to edit this layer). A
            // `Button` — not `onTapGesture` — for focus, haptics, and VoiceOver.
            Button(action: onFocus) {
                HStack(spacing: tokens.spacing.m) {
                    Image(systemName: layer.kind.iconName)
                        .font(.body)
                        .foregroundStyle(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: 26)

                    Text(layer.kind.displayName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isEnabled ? .primary : .secondary)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: $isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityLabel("\(layer.kind.displayName) enabled")
        }
    }

    // MARK: - Line 2 — blend picker · opacity slider

    private var compositingLine: some View {
        HStack(spacing: tokens.spacing.s) {
            blendMenu

            Slider(value: $opacity, in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("\(layer.kind.displayName) opacity")
                .accessibilityValue("\(opacityPercent) percent")

            Text("\(opacityPercent)%")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
        // A disabled layer is bypassed, so its compositing controls read as
        // inactive: dim and disable them.
        .opacity(isEnabled ? 1 : Double(tokens.opacity.chipMuted))
        .disabled(!isEnabled)
    }

    private var blendMenu: some View {
        Menu {
            ForEach(BlendMode.allCases, id: \.self) { mode in
                Button {
                    onSetBlendMode(mode)
                    haptics.lightImpact()
                } label: {
                    if mode == layer.blendMode {
                        Label(mode.displayName, systemImage: "checkmark")
                    } else {
                        Text(mode.displayName)
                    }
                }
            }
        } label: {
            HStack(spacing: tokens.spacing.hairline) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 10))
                Text(layer.blendMode.displayName)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, tokens.spacing.xxs)
            .padding(.vertical, tokens.spacing.hairline)
            .background(
                RoundedRectangle(cornerRadius: tokens.radius.xs, style: .continuous)
                    .fill(.tint.opacity(Double(tokens.opacity.chipFill)))
            )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("\(layer.kind.displayName) blend mode")
        .accessibilityValue(layer.blendMode.displayName)
    }
}
