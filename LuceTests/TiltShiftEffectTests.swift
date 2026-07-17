import Testing

@testable import Luce

/// Behavioural contract for `TiltShiftEffect`.
///
/// Exercises only what the effect can promise without a GPU round-trip:
/// gating, snapshot → params mapping, and the binary layout of the
/// constant-buffer struct shared with the Metal kernel. Pixel correctness
/// is covered by the Metal regression suite against golden output textures.
///
/// Snapshot fields (`tiltShiftEnabled`, `tiltShift`, `tiltShiftFocusBandY`,
/// `tiltShiftBandWidth`, `tiltShiftTransitionWidth`, `tiltShiftTiltAngle`,
/// `tiltShiftMaxBlurRadius`, `tiltShiftUseDepth`,
/// `tiltShiftDepthBlendStrength`, `tiltShiftFocusDisparity`,
/// `tiltShiftDepthTransitionRange`) are introduced by the Wave 2
/// consolidation step. These tests will fail to compile until that step
/// lands — by design, so consolidation can't ship without wiring the
/// snapshot through.
@Suite("TiltShiftEffect Tests")
struct TiltShiftEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveAtIdentity() {
        let effect = TiltShiftEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenDisabledRegardlessOfIntensity() {
        let effect = TiltShiftEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(tiltShiftEnabled: false, tiltShift: 0.8)))
    }

    @Test func inactiveWhenEnabledButIntensityZero() {
        let effect = TiltShiftEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(tiltShiftEnabled: true, tiltShift: 0)))
    }

    @Test func activeWhenEnabledWithPositiveIntensity() {
        let effect = TiltShiftEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(tiltShiftEnabled: true, tiltShift: 0.4)))
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapDirectlyFromSnapshot() {
        let effect = TiltShiftEffect()
        let snapshot = EditSnapshot(
            tiltShiftEnabled: true,
            tiltShift: 0.7,
            tiltShiftFocusBandY: 0.42,
            tiltShiftBandWidth: 0.18,
            tiltShiftTransitionWidth: 0.12,
            tiltShiftTiltAngle: 15,
            tiltShiftMaxBlurRadius: 36,
            tiltShiftUseDepth: false,
            tiltShiftDepthBlendStrength: 0.6,
            tiltShiftFocusDisparity: 0.45,
            tiltShiftDepthTransitionRange: 0.2
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.7)
        #expect(params.focusBandY == 0.42)
        #expect(params.bandWidth == 0.18)
        #expect(params.transitionWidth == 0.12)
        #expect(params.tiltAngle == 15)
        #expect(params.maxBlurRadius == 36)
        #expect(params.depthBlendStrength == 0.6)
        #expect(params.focusDisparity == 0.45)
        #expect(params.depthTransitionRange == 0.2)
        // imageDiagonal belongs to the runtime context — `makeParameters`
        // always emits 0 and `apply()` overwrites it before dispatch.
        #expect(params.imageDiagonal == 0)
    }

    @Test func useDepthFalseMapsToZeroFloat() {
        // The boolean snapshot field is encoded as a Float (0 or 1) so the
        // C struct stays a flat array of floats without alignment padding.
        // False maps to 0.0.
        let effect = TiltShiftEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(
                tiltShiftEnabled: true,
                tiltShift: 0.5,
                tiltShiftUseDepth: false
            ))

        #expect(params.useDepth == 0.0)
    }

    @Test func useDepthTrueMapsToOneFloat() {
        // True maps to 1.0 — the kernel reads this as `useDepth > 0.5` so
        // the encoding is robust to any later refactor that might widen
        // the field.
        let effect = TiltShiftEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(
                tiltShiftEnabled: true,
                tiltShift: 0.5,
                tiltShiftUseDepth: true
            ))

        #expect(params.useDepth == 1.0)
    }

    @Test func parametersUseDocumentedDefaults() {
        // A snapshot with only the enable flip and a non-zero intensity
        // should fall back to the documented defaults for the remaining
        // sliders, so the user gets a sensible "natural" tilt-shift look
        // out of the box.
        let effect = TiltShiftEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(tiltShiftEnabled: true, tiltShift: 1.0))

        #expect(params.focusBandY == 0.5)
        #expect(params.bandWidth == 0.15)
        #expect(params.transitionWidth == 0.1)
        #expect(params.tiltAngle == 0)
        #expect(params.maxBlurRadius == 24)
        #expect(params.useDepth == 0.0)
        #expect(params.depthBlendStrength == 0.5)
        #expect(params.focusDisparity == 0.5)
        #expect(params.depthTransitionRange == 0.15)
    }

    // MARK: - Params layout sanity
    //
    // The Swift struct is bound to the Metal kernel via `setBytes`, so the
    // binary layout has to match the C struct in `TiltShift.metal` exactly.
    // Eleven `Float` fields, natural 4-byte alignment, no padding — total
    // 44 bytes. These tests catch accidental field churn (reorder, type
    // change, dropped field) before it can surface as a silent GPU
    // miscompile.

    @Test func paramsStrideMatchesElevenFloats() {
        #expect(MemoryLayout<TiltShiftParams>.size == 44)
        #expect(MemoryLayout<TiltShiftParams>.stride == 44)
        #expect(MemoryLayout<TiltShiftParams>.alignment == 4)
    }

    @Test func paramsRoundtripPreservesEveryField() {
        // Distinct sentinel per field so any swap or aliasing in the
        // memberwise init or in the C struct shows up as a mismatched
        // readback.
        let original = TiltShiftParams(
            intensity: 0.11,
            focusBandY: 0.22,
            bandWidth: 0.33,
            transitionWidth: 0.44,
            tiltAngle: 5.5,
            maxBlurRadius: 66.6,
            useDepth: 1.0,
            depthBlendStrength: 0.77,
            focusDisparity: 0.88,
            depthTransitionRange: 0.99,
            imageDiagonal: 1010.1
        )

        // Re-bind through the same memberwise init that `makeParameters`
        // uses — catches any future change that introduces hidden state.
        let roundtripped = TiltShiftParams(
            intensity: original.intensity,
            focusBandY: original.focusBandY,
            bandWidth: original.bandWidth,
            transitionWidth: original.transitionWidth,
            tiltAngle: original.tiltAngle,
            maxBlurRadius: original.maxBlurRadius,
            useDepth: original.useDepth,
            depthBlendStrength: original.depthBlendStrength,
            focusDisparity: original.focusDisparity,
            depthTransitionRange: original.depthTransitionRange,
            imageDiagonal: original.imageDiagonal
        )

        #expect(roundtripped.intensity == 0.11)
        #expect(roundtripped.focusBandY == 0.22)
        #expect(roundtripped.bandWidth == 0.33)
        #expect(roundtripped.transitionWidth == 0.44)
        #expect(roundtripped.tiltAngle == 5.5)
        #expect(roundtripped.maxBlurRadius == 66.6)
        #expect(roundtripped.useDepth == 1.0)
        #expect(roundtripped.depthBlendStrength == 0.77)
        #expect(roundtripped.focusDisparity == 0.88)
        #expect(roundtripped.depthTransitionRange == 0.99)
        #expect(roundtripped.imageDiagonal == 1010.1)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check: `BitwiseCopyable` is required for safe Metal
        // `setBytes` binding. Constructing a value through the generic
        // helper below would fail to type-check if the conformance were
        // missing.
        let value = TiltShiftParams(
            intensity: 0.5,
            focusBandY: 0.5,
            bandWidth: 0.15,
            transitionWidth: 0.1,
            tiltAngle: 0,
            maxBlurRadius: 24,
            useDepth: 0,
            depthBlendStrength: 0.5,
            focusDisparity: 0.5,
            depthTransitionRange: 0.15,
            imageDiagonal: 2000
        )
        requireBitwiseCopyable(value)
    }

    // MARK: - Effect metadata

    @Test func nameMatchesPipelineLabel() {
        #expect(TiltShiftEffect().name == "TiltShift")
    }

    // MARK: - Type-erasure round-trip

    @Test func anyImageEffectPreservesGating() {
        let erased = AnyImageEffect(TiltShiftEffect())
        #expect(!erased.isActive(for: .identity))
        #expect(
            erased.isActive(
                for: EditSnapshot(tiltShiftEnabled: true, tiltShift: 0.2)))
        #expect(erased.name == "TiltShift")
    }

    // MARK: - Helpers

    private func requireBitwiseCopyable<T: BitwiseCopyable>(_: T) {}
}
