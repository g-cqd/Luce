import Metal

// MARK: - Parameters

/// Mirrors `TiltShiftParams` in TiltShift.metal byte-for-byte. All-`Float`
/// natural 4-byte alignment, no padding. Reordering either side without
/// the other would surface only as a silent GPU miscompile — the layout
/// test in `TiltShiftEffectTests` catches that.
struct TiltShiftParams: BitwiseCopyable, Sendable {
    /// Master wet/dry blend, `[0, 1]`. Scales the final composite mix; at 0
    /// the kernel still runs but the output equals the input. The pipeline
    /// short-circuits via `isActive` long before that point.
    var intensity: Float

    /// Normalized Y coordinate of the focus band centre, `[0, 1]`. Default
    /// 0.5 puts the in-focus stripe across the horizon. Coordinate convention
    /// matches Metal pixel space (0 = top, 1 = bottom).
    var focusBandY: Float

    /// Half-width of the fully-sharp band in normalized image coordinates,
    /// `[0, 0.5]`. The band extends `±bandWidth` from the focus line before
    /// the transition starts. Default 0.15 ≈ 30 % of the frame stays sharp.
    var bandWidth: Float

    /// Soft falloff distance past the band edge, `[0, 0.3]`. The mask ramps
    /// from 0 at `bandWidth` to 1 at `bandWidth + transitionWidth` via
    /// `smoothstep`, so the user can dial "hard edge" vs "diorama haze".
    var transitionWidth: Float

    /// Band rotation in degrees, `[-90, +90]`. 0 keeps the band horizontal;
    /// positive values tilt counter-clockwise to mimic a swung view-camera
    /// front standard. Stored in degrees so persisted snapshots stay
    /// human-readable; the kernel converts to radians once per pixel.
    var tiltAngle: Float

    /// Maximum Gaussian blur radius in pixels at the fully-defocused
    /// regions. Resolution-aware callers should still pick a value
    /// appropriate for the working resolution; the kernel clamps to
    /// `MAX_RADIUS = 64` per the locked Gaussian budget.
    var maxBlurRadius: Float

    /// 0 or 1, encoded as Float so the struct stays a flat array (no
    /// alignment padding on the C side). When 1 and a disparity texture
    /// is bound, the kernel blends in a depth-based mask; otherwise
    /// gradient-only.
    var useDepth: Float

    /// How much depth contributes vs the gradient when depth is available,
    /// `[0, 1]`. 0 = gradient only (classic tilt-shift), 1 = depth only
    /// (focus plane snaps to scene geometry). Default 0.5 mixes both so the
    /// effect retains its diorama character while respecting the subject.
    var depthBlendStrength: Float

    /// Disparity centre that should appear in focus, `[0, 1]`. Apple's
    /// `DisparityFloat16` channel runs 0 (far) → 1 (near), so 0.5 corresponds
    /// to mid-scene depth. Only consulted when `useDepth == 1`.
    var focusDisparity: Float

    /// Soft falloff distance on the depth mask, `[0.01, 1.0]`. The depth
    /// mask uses `smoothstep(0, depthTransitionRange, |disp - focusDisparity|)`
    /// so 0.15 gives a "reasonable subject" depth-of-field cone.
    var depthTransitionRange: Float

    /// Image diagonal in pixels. Written in `apply()` from
    /// `context.imageDiagonal`. Reserved for resolution-independent blur
    /// scaling; currently unread but retained so future tuning doesn't
    /// break the struct layout.
    var imageDiagonal: Float
}

// MARK: - Effect

/// Tilt-shift defocus simulation — the classic "miniature toy" look.
///
/// Implements a procedural gradient-band blur that simulates a tilted focus
/// plane. The in-focus stripe is defined by `focusBandY`, `bandWidth` and
/// `tiltAngle`; everything outside ramps to a variable-radius Gaussian blur
/// whose maximum spans `maxBlurRadius` pixels.
///
/// When `useDepth` is on AND `context.depthData?.disparity` is present, the
/// gradient mask is blended with a true depth-of-field mask centred on
/// `focusDisparity` — combining diorama character with scene-aware blur.
/// When depth is absent the effect gracefully falls back to gradient-only,
/// matching the canonical tilt-shift look every camera bag has ever owned.
///
/// Four-kernel pipeline:
///   1. `tiltshift_compute_mask` → R16F focus mask (1 = fully blurred)
///   2. `tiltshift_blur_h`       → variable-radius horizontal blur
///   3. `tiltshift_blur_v`       → variable-radius vertical blur
///   4. `tiltshift_composite`    → wet/dry blend gated by intensity
///
/// The variable-radius blur uses 16 jittered taps per pixel (the same budget
/// as PetzvalSwirl), with the effective sample step scaled by the per-pixel
/// mask. Cheaper than a per-pixel Gaussian recompute and visually
/// indistinguishable at the resolutions Luce ships at.
nonisolated struct TiltShiftEffect: MultiPassEffect {
    let name = "TiltShift"

    typealias Parameters = TiltShiftParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.tiltShiftEnabled && snapshot.tiltShift > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> TiltShiftParams {
        TiltShiftParams(
            intensity: snapshot.tiltShift,
            focusBandY: snapshot.tiltShiftFocusBandY,
            bandWidth: snapshot.tiltShiftBandWidth,
            transitionWidth: snapshot.tiltShiftTransitionWidth,
            tiltAngle: snapshot.tiltShiftTiltAngle,
            maxBlurRadius: snapshot.tiltShiftMaxBlurRadius,
            useDepth: snapshot.tiltShiftUseDepth ? 1.0 : 0.0,
            depthBlendStrength: snapshot.tiltShiftDepthBlendStrength,
            focusDisparity: snapshot.tiltShiftFocusDisparity,
            depthTransitionRange: snapshot.tiltShiftDepthTransitionRange,
            imageDiagonal: 0
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.imageDiagonal = context.imageDiagonal

        // Graceful depth fallback — gradient-only is the canonical
        // tilt-shift look, not an error path.
        let disparity = context.depthData?.disparity
        if disparity == nil {
            params.useDepth = 0
        }

        let maskDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float,
            width: input.width,
            height: input.height,
            mipmapped: false
        )
        maskDescriptor.usage = [.shaderRead, .shaderWrite]
        maskDescriptor.storageMode = .private
        guard let mask = context.metal.device.makeTexture(descriptor: maskDescriptor) else {
            throw MetalContextError.textureCreationFailed
        }

        let temp1 = try context.makeTemp()
        let temp2 = try context.makeTemp()
        let output = try context.makeTemp()

        // Bind input as a sentinel into the disparity slot when depth is
        // absent — keeps the kernel binding signature uniform; `useDepth ==
        // 0` makes the read dead code.
        let depthOrSelf = disparity ?? input
        try context.metal.dispatch(
            functionName: "tiltshift_compute_mask",
            inputs: [input, depthOrSelf], output: mask,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "tiltshift_blur_h",
            inputs: [input, mask], output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "tiltshift_blur_v",
            inputs: [temp1, mask], output: temp2,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "tiltshift_composite",
            inputs: [input, temp2, mask], output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
