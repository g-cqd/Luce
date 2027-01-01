import SwiftUI

/// The reorderable **generic** edit-layer panel (design §5) — the visible surface
/// of the user-redesigned layer system.
///
/// One row per ``EditLayer`` in execution order (`layers[0]` = base): the layer's
/// name, a per-layer enable toggle, focus/selection state, and — for non-base
/// layers — a per-layer opacity slider and a blend-mode ``Menu`` picker that route
/// through the one-undo-step mutation path. Tapping a row **focuses** it, so the
/// whole adjustment panel below binds to that layer's full snapshot (§5.1). Rows
/// drag-to-reorder (`.onMove`) and swipe-to-delete (`.onDelete`) — except the last
/// layer, which can never be removed (always ≥ 1 layer). A `+` menu adds a fresh
/// neutral layer or duplicates the focused one.
///
/// The **base** row carries a RAW badge and offers no opacity/blend: its develop
/// drives the single sensor decode and it composites over the RAW-developed
/// source, so its opacity/blend are not user surfaces here (design decision 1).
///
/// Every mutation routes through ``AdjustmentPresenter`` → the document's owned
/// stack, so each reorder / add / remove / toggle is exactly one undo step.
struct LayerStackPanel: View {
    let adjustments: AdjustmentPresenter

    /// Whether the panel renders its own "Layers" title + add-menu header. `true`
    /// for a standalone panel; `false` when hosted inside ``LayerSheetContent``,
    /// whose navigation bar already supplies the title and an add affordance, so
    /// the in-panel header would read as a duplicate title.
    var showsHeader: Bool = true

    @Environment(\.designTokens) private var tokens
    @Environment(\.haptics) private var haptics

    private static let rowHeight: CGFloat = 62
    private static let rowInset: CGFloat = 6
    private static let maxVisibleRows = 6

    private var totalRowHeight: CGFloat { Self.rowHeight + Self.rowInset * 2 }

    private var listHeight: CGFloat {
        CGFloat(min(adjustments.layers.count, Self.maxVisibleRows)) * totalRowHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xs) {
            if showsHeader {
                header
            }
            layerList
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
            Button {
                adjustments.addLayer()
                haptics.lightImpact()
            } label: {
                Label("New Layer", systemImage: "plus.square")
            }
            Button {
                adjustments.duplicateFocusedLayer()
                haptics.lightImpact()
            } label: {
                Label("Duplicate Focused Layer", systemImage: "plus.square.on.square")
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
        }
        .accessibilityLabel("Add layer")
        .accessibilityHint("Add a new edit layer or duplicate the focused one")
    }

    // MARK: - List

    private var layerList: some View {
        List {
            ForEach(Array(adjustments.layers.enumerated()), id: \.element.id) { index, layer in
                LayerRow(
                    layer: layer,
                    isBase: index == 0,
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
                // step. The document refuses to remove the last remaining layer.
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
}

/// A single generic-layer row. Line 1: a glyph · name · enable toggle (the focus
/// target). Line 2 (non-base layers): a blend-mode ``Menu`` picker and an opacity
/// slider with a live percentage readout. The base row shows a RAW badge instead
/// of compositing controls. Focus/selection is a tinted highlight. Private — its
/// chrome comes from the enclosing ``LayerStackPanel``.
private struct LayerRow: View {
    let layer: EditLayer
    let isBase: Bool
    let isFocused: Bool
    let rowHeight: CGFloat
    let onFocus: () -> Void
    @Binding var isEnabled: Bool
    @Binding var opacity: Float
    let onSetBlendMode: (BlendMode) -> Void

    @Environment(\.designTokens) private var tokens
    @Environment(\.haptics) private var haptics

    private var opacityPercent: Int {
        CheckedFloatCast.toInt((opacity * 100).rounded(), clampingTo: 0...100)
    }
    private var glyph: String { isBase ? "photo.stack" : "square.stack.3d.up" }

    var body: some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xs) {
            titleLine
            if isBase {
                baseLine
            } else {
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
        .accessibilityLabel(layer.name)
        .accessibilityValue(isFocused ? "Editing" : "")
        .accessibilityHint("Tap to edit this layer. Swipe to delete. Long-press to reorder.")
    }

    // MARK: - Line 1 — glyph · name · enable

    private var titleLine: some View {
        HStack(spacing: tokens.spacing.m) {
            Button(action: onFocus) {
                HStack(spacing: tokens.spacing.m) {
                    Image(systemName: glyph)
                        .font(.body)
                        .foregroundStyle(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: 26)

                    Text(layer.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isEnabled ? .primary : .secondary)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // The base is never removable and is always effective; its enable
            // toggle would be meaningless (nothing composites it), so hide it.
            if !isBase {
                Toggle("", isOn: $isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .accessibilityLabel("\(layer.name) enabled")
            }
        }
    }

    // MARK: - Line 2 (base) — RAW badge

    private var baseLine: some View {
        HStack(spacing: tokens.spacing.s) {
            Text("BASE · RAW develop")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: - Line 2 (higher layers) — blend picker · opacity slider

    private var compositingLine: some View {
        HStack(spacing: tokens.spacing.s) {
            blendMenu

            Slider(value: $opacity, in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("\(layer.name) opacity")
                .accessibilityValue("\(opacityPercent) percent")

            Text("\(opacityPercent)%")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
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
        .accessibilityLabel("\(layer.name) blend mode")
        .accessibilityValue(layer.blendMode.displayName)
    }
}
