/// How an ``EffectLayer``'s output is combined with the accumulator beneath it.
///
/// ``normal`` is a straight replacement — the layer's output *becomes* the next
/// input, i.e. today's flat chain, which is what lets the implicit default stack
/// render byte-identically (the executor's fast path, design §4.2). The
/// additional photographic / Porter-Duff modes (multiply, screen, overlay, soft
/// light, add, subtract) composite through the `layer_composite` Metal kernel
/// (design §4.3, §9 Slice 4): the kernel computes `blended = f(base, layer)` per
/// mode, then `out = mix(base, blended, opacity)`, all in the working
/// `rgba16Float` **linear** space so extended-range (>1) HDR headroom is
/// preserved for the linear modes.
///
/// The blend math (`base` = accumulator `b`, `layer` = source `s`, per channel):
///   - ``normal``    — `s` (Porter-Duff *over* once mixed by opacity)
///   - ``multiply``  — `b · s`
///   - ``screen``    — `b + s − b·s`  (= `1 − (1−b)(1−s)`)
///   - ``overlay``   — `b<0.5 ? 2·b·s : 1 − 2(1−b)(1−s)`  (hard-light with the
///                      base selecting the branch)
///   - ``softLight`` — the W3C Compositing-and-Blending soft-light on saturated
///                      inputs (see the kernel; a tonal mode, clamped to `[0,1]`)
///   - ``add``       — `b + s`  (linear dodge; unclamped — the HDR mode)
///   - ``subtract``  — `max(b − s, 0)`  (floored — no negative light)
///
/// `String`-backed and `CaseIterable` for the same forward-compatibility and
/// UI-enumeration reasons as ``EffectKind``: a new mode stays a safe raw string
/// and the blend picker enumerates cases automatically.
nonisolated enum BlendMode: String, Codable, CaseIterable, Sendable {
    /// Straight replacement — the layer output becomes the next input. The only
    /// mode that takes the executor's byte-identical fast path (at full opacity).
    case normal
    /// `b · s` — darkens; white is neutral, black stays black.
    case multiply
    /// `b + s − b·s` — lightens; black is neutral, white stays white.
    case screen
    /// Hard-light with the base selecting the branch — multiplies shadows,
    /// screens highlights (a contrast blend).
    case overlay
    /// W3C soft-light — a gentle contrast blend, defined on the `[0,1]` tonal
    /// range (inputs saturated for the math).
    case softLight
    /// `b + s` (linear dodge) — additive; the linear/HDR mode, kept unclamped so
    /// summed highlights keep their extended-range headroom.
    case add
    /// `max(b − s, 0)` — subtractive; floored at 0 (linear space has no negative
    /// light).
    case subtract

    /// Stable integer selector handed to the `layer_composite` kernel's `mode`
    /// param. **Load-bearing contract:** these values must match the `constant`
    /// selectors in `LayerComposite.metal` one-for-one. Deliberately *not* the
    /// enum's declaration ordinal (which the `String` raw value decouples from)
    /// so reordering / inserting cases can never silently repoint the kernel.
    var compositeSelector: UInt32 {
        switch self {
            case .normal: 0
            case .multiply: 1
            case .screen: 2
            case .overlay: 3
            case .softLight: 4
            case .add: 5
            case .subtract: 6
        }
    }

    /// Human-readable name for the per-layer blend picker (design §5.2).
    var displayName: String {
        switch self {
            case .normal: "Normal"
            case .multiply: "Multiply"
            case .screen: "Screen"
            case .overlay: "Overlay"
            case .softLight: "Soft Light"
            case .add: "Add"
            case .subtract: "Subtract"
        }
    }
}
