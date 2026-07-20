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
    /// effect's output is allocated before its inputs are aliased. The
    /// allocator falls back to direct `makeTexture` per allocation when
    /// the heap is unavailable.
    ///
    /// The single source of truth for the pool size. Both call sites used
    /// `8` before this refactor (`ImagePipeline.heapCapacity` and a
    /// hardcoded `8` in `ProcessingCoordinator`, equal by contract); they
    /// now share this constant.
    nonisolated static let heapCapacity = 8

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
    ///     effect's own `isActive(for:)`. This slice honors only the
    ///     full-opacity / ``BlendMode/normal`` **fast path** (a layer's output
    ///     becomes the next input, exactly like the flat chain), so
    ///     ``EffectRegistry/defaultStack()`` renders byte-identically to the
    ///     flat path. Opacity/blend compositing (a `layer_composite` kernel)
    ///     is a later slice; a non-default value trips a debug assertion and
    ///     otherwise no-ops onto the fast path.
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
            // enabled, opacity 1, blend `.normal` — this loop issues exactly
            // the same `apply` / `releaseAll` sequence as the flat `effects`
            // loop below, so it renders byte-identically. It diverges only
            // when a layer is reordered, duplicated, or disabled (later
            // slices), or once opacity/blend compositing exists.
            for layer in layers {
                guard layer.isEnabled else { continue }
                // Terminal (frame) kinds never run through the effect loop — they
                // extend the canvas and composite in the terminal `frames` stage
                // below (design §4.4). The stack may carry a frame layer for the
                // UI, but its execution stays terminal, so skip it here (and never
                // resolve it via `EffectRegistry.makeEffect`, which precondition-
                // fails on terminal kinds). Keeps the layered path byte-identical:
                // no production stack contains a terminal layer this slice.
                guard !layer.kind.isTerminal else { continue }
                // Fast path only this slice: there is no `layer_composite`
                // kernel yet, so a non-default opacity/blend cannot be
                // honored. Assert so a caller that sets one before that slice
                // fails loudly in debug rather than shipping a silently-wrong
                // image; release builds no-op onto the full-opacity fast path.
                assert(
                    layer.opacity >= 1 && layer.blendMode == .normal,
                    "EffectLayer opacity/blend compositing lands in a later slice; "
                        + "PipelineExecutor.run honors only opacity 1 / .normal this slice."
                )
                let effect = EffectRegistry.makeEffect(for: layer.kind)
                guard effect.isActive(for: snapshot) else { continue }
                current = try effect.apply(input: current, snapshot: snapshot, context: context)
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
