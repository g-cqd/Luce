import CoreImage
import Metal

// MARK: - PipelineExecutor

/// The single, shared execution engine for the Metal effect chain.
///
/// Historically `ImagePipeline.processMasked` and
/// `ProcessingCoordinator.processSnapshot` each carried a byte-for-byte
/// copy of the same loop: build one command buffer, pool intermediates on
/// an input-sized heap, run the ordered `[AnyImageEffect]` (skipping
/// inactive effects), run the terminal `[AnyFrame]` stage, commit, and
/// convert the final texture back to a `CIImage`. Two copies of one loop
/// is exactly the duplication the effect-layer system must not inherit —
/// so the loop lives here once and both call sites delegate to `run`.
///
/// This is a pure, stateless namespace: `run` owns no state, touches
/// nothing outside the command buffer it creates, and is `nonisolated` so
/// both (already-`nonisolated`) call sites invoke it without an actor hop.
enum PipelineExecutor {
    /// Worst-case live-set across the chain: `LocalContrastEffect` peaks
    /// at six concurrent temps inside one `apply`; +1 for the input
    /// surviving the same scope; +1 for transient overlap when an
    /// effect's output is allocated before its inputs are aliased; **+1 for
    /// the layer-composite temp** (design §4.3). The allocator falls back to
    /// direct `makeTexture` per allocation when the heap is unavailable.
    ///
    /// The single source of truth for the pool size. Both call sites used
    /// `8` before the executor unification (`ImagePipeline.heapCapacity` and a
    /// hardcoded `8` in `ProcessingCoordinator`, equal by contract); Slice 4
    /// bumps it `8 → 9`: a compositing layer holds its effect's output *and*
    /// the accumulator beneath it live while it allocates the composite
    /// destination, so the peak live set rises by exactly one temp. `releaseAll`
    /// runs once per layer (after the composite), so peak memory stays flat with
    /// stack depth regardless. Correctness was already safe under pressure via
    /// the direct-`makeTexture` fallback; this bump only keeps the composite on
    /// the fast heap path.
    nonisolated static let heapCapacity = 9

    /// Runs `effects` (in array order) then the terminal `frames` stage
    /// against `snapshot` on a single command buffer, commits, and returns
    /// the final texture as a `CIImage`.
    ///
    /// Semantics are byte-for-byte those of the two loops it replaces:
    ///   - each effect is skipped at zero cost when `isActive(for:)` is
    ///     false;
    ///   - consumed intermediates are marked aliasable via
    ///     `allocator.releaseAll(except:)` at chain granularity (never
    ///     mid-`apply`, which would race a composite's in-flight reads);
    ///   - frames run terminally, *outside* the input-sized heap allocator
    ///     (their output canvas extends past the input, so the heap — sized
    ///     to input dims — could not alias their fresh larger textures);
    ///   - one `commitAndWait` for the whole chain;
    ///   - `ImagePipelineError.outputConversionFailed` on the terminal
    ///     `makeCIImage`.
    ///
    /// The two call-site-specific inputs are parameterized rather than
    /// duplicated:
    ///   - `depthData`: the coordinator reads it from a `Mutex`; the
    ///     pipeline threads it through from `process(...)`. Both resolve to
    ///     a concrete `DepthData?` before calling in.
    ///   - `referenceDiagonal`: the HQ-zoom overlay passes the full-source
    ///     diagonal so size-scaled effects (grain, halation, blur radii)
    ///     match the magnified base preview; `nil` means use the input
    ///     texture's own diagonal (the coordinator's only mode, and the
    ///     full-frame base/export default).
    ///
    /// `layers` is the effect-layer system's opt-in (design
    /// `Docs/Design/EffectLayerSystem.md`, §4.2):
    ///   - `nil` (both production call sites, this slice): run the legacy flat
    ///     `effects` chain, unchanged and byte-for-byte as before.
    ///   - non-`nil`: run the ordered `[EffectLayer]` instead — each layer's
    ///     ``EffectKind`` is resolved to its effect via ``EffectRegistry`` and
    ///     applied in order, gated first by `layer.isEnabled` then by the
    ///     effect's own `isActive(for:)`. A layer at full opacity /
    ///     ``BlendMode/normal`` takes the **fast path** (its output becomes the
    ///     next input, exactly like the flat chain), so
    ///     ``EffectRegistry/defaultStack()`` renders byte-identically to the
    ///     flat path. A layer with non-default opacity or blend
    ///     (``EffectLayer/requiresCompositing``) instead renders its effect into
    ///     a fresh texture and composites it onto the accumulator via the
    ///     `layer_composite` kernel (design §4.3) — one extra dispatch, paid only
    ///     by that layer.
    ///
    /// The terminal `frames` stage runs identically in both modes — frames are
    /// not layer kinds this slice (design §4.4).
    nonisolated static func run(
        inputTexture: MTLTexture,
        snapshot: EditSnapshot,
        effects: ContiguousArray<AnyImageEffect>,
        frames: ContiguousArray<AnyFrame>,
        metal: MetalContext,
        depthData: DepthData?,
        referenceDiagonal: Float? = nil,
        layers: [EffectLayer]? = nil,
        heapCapacity: Int = PipelineExecutor.heapCapacity
    ) async throws -> CIImage {
        let commandBuffer = try metal.makeCommandBuffer()

        let w = inputTexture.width
        let h = inputTexture.height

        // Per-process heap pools intermediate temps in one contiguous
        // VM region. `makeHeap` returns nil under memory pressure; the
        // allocator falls back to direct `makeTexture` transparently.
        let heap = metal.makeHeap(width: w, height: h, capacity: heapCapacity)
        let allocator = HeapTextureAllocator(metal: metal, heap: heap, width: w, height: h)

        // Size-scaled effects (grain, halation, blur radii, …) key off the
        // *full image* diagonal so they render at the same relative scale
        // regardless of the tile being processed. For a full-frame render
        // (base preview, export) that is the input texture's own diagonal;
        // for an HQ zoom crop the caller passes the full source diagonal so
        // the overlay matches the magnified base preview instead of
        // re-scaling every film/lens effect to the crop.
        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: w,
            height: h,
            imageDiagonal: referenceDiagonal ?? sqrtf(Float(w * w + h * h)),
            allocator: allocator,
            depthData: depthData
        )

        var current = inputTexture

        if let layers {
            // Layered path (design §4.2). For the default stack — every layer
            // enabled, opacity 1, blend `.normal` — every layer takes the fast
            // path below, so this loop issues exactly the same `apply` /
            // `releaseAll` sequence as the flat `effects` loop and renders
            // byte-identically. It diverges only when a layer is reordered,
            // duplicated, disabled, or given a non-default opacity / blend.
            for layer in layers {
                guard layer.isEnabled else { continue }
                // Terminal (frame) kinds never run through the effect loop — they
                // extend the canvas and composite in the terminal `frames` stage
                // below (design §4.4). The stack may carry a frame layer for the
                // UI, but its execution stays terminal, so skip it here (and never
                // resolve it via `EffectRegistry.makeEffect`, which precondition-
                // fails on terminal kinds). Frames also never expose opacity/blend
                // in the UI, so nothing is lost by skipping them here.
                guard !layer.kind.isTerminal else { continue }
                let effect = EffectRegistry.makeEffect(for: layer.kind)
                guard effect.isActive(for: snapshot) else { continue }

                // The effect always renders into a fresh texture. `base` is the
                // accumulator *before* this layer; `out` is the layer's effect
                // output. Both stay live across the composite below.
                let base = current
                let out = try effect.apply(input: base, snapshot: snapshot, context: context)

                if layer.requiresCompositing {
                    // Non-fast path (design §4.3): mix the layer output over the
                    // accumulator with this layer's opacity + blend. One extra
                    // dispatch, and only for a layer that actually uses a
                    // non-default opacity/blend — the default stack pays nothing.
                    // `base` and `out` are both read by the kernel, so neither can
                    // be aliased until after it is encoded.
                    let composited = try context.makeTemp()
                    try context.metal.dispatch(
                        functionName: "layer_composite",
                        inputs: [base, out],
                        output: composited,
                        params: LayerCompositeParams(
                            opacity: max(0, min(layer.opacity, 1)),
                            mode: layer.blendMode.compositeSelector
                        ),
                        commandBuffer: context.commandBuffer
                    )
                    current = composited
                } else {
                    // Fast path — byte-identical to the flat chain: the layer's
                    // output simply becomes the next input, no composite dispatch.
                    current = out
                }
                allocator.releaseAll(except: current)
            }
        } else {
            for effect in effects {
                guard effect.isActive(for: snapshot) else { continue }
                current = try effect.apply(input: current, snapshot: snapshot, context: context)
                // Every previously-live intermediate other than `current` is
                // consumed once `apply` returns. Marking them aliasable lets
                // the heap reuse their slots for the next effect. Aliasing
                // happens at chain granularity — mid-apply would race the
                // composite's in-flight reads.
                allocator.releaseAll(except: current)
            }
        }

        // Frames composite onto the same command buffer but skip
        // `allocator`: their output textures are larger than the input
        // (image centred inside a border or perforation) and the heap
        // was sized to input dimensions. No `releaseAll` between
        // iterations because each frame emits a fresh larger texture
        // that the heap couldn't alias anyway.
        for frame in frames {
            guard frame.isActive(for: snapshot) else { continue }
            current = try frame.apply(input: current, snapshot: snapshot, context: context)
        }

        try await metal.commitAndWait(commandBuffer)

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }
}

// MARK: - Layer composite parameters

/// Shader parameters for the `layer_composite` kernel
/// (`Luce/Processing/Shaders/LayerComposite.metal`).
///
/// `BitwiseCopyable` for `MetalContext.dispatch`'s `setBytes` binding. The field
/// layout must match the Metal `struct LayerCompositeParams` exactly:
/// `float opacity` at offset 0, `uint mode` at offset 4 (8 bytes, no padding).
nonisolated struct LayerCompositeParams: BitwiseCopyable, Sendable {
    /// Fraction of the layer's output mixed over the accumulator, `[0,1]`.
    var opacity: Float
    /// The blend selector — ``BlendMode/compositeSelector`` (kept in lockstep
    /// with the `constant kBlend*` selectors in the kernel).
    var mode: UInt32
}
