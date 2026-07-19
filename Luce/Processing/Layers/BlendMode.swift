/// How an ``EffectLayer``'s output is combined with the accumulator beneath it.
///
/// Slice 1 ships only ``normal`` — a straight replacement, i.e. the layer's
/// output *becomes* the next input. That is exactly today's flat chain, which
/// is what lets the implicit default stack render byte-identically (the
/// executor's fast path, design §4.2). The additional photographic /
/// Porter-Duff modes (multiply, screen, overlay, …) arrive with the
/// `layer_composite` Metal kernel in a later slice (design §4.3, §9 Slice 4);
/// until then a non-``normal`` mode has no kernel to composite with and is
/// rejected by an executor assertion.
///
/// `String`-backed and `CaseIterable` for the same forward-compatibility and
/// UI-enumeration reasons as ``EffectKind``.
nonisolated enum BlendMode: String, Codable, CaseIterable, Sendable {
    /// Straight replacement — the layer output becomes the next input.
    case normal
}
