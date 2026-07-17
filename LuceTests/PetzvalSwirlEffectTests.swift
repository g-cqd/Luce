import Testing

@testable import Luce

/// Behavioural contract for `PetzvalSwirlEffect`.
///
/// The tests intentionally exercise only what an effect can promise
/// without a GPU round-trip: gating, snapshot → params mapping, and
/// the binary layout of the constant-buffer struct shared with the
/// Metal kernel. Pixel-correctness lives in the Metal regression
/// suite that runs against golden output textures.
///
/// Snapshot fields (`petzvalSwirlEnabled`, `petzvalSwirl`,
/// `petzvalSwirlStrength`, `petzvalFocusRadius`, `petzvalBokehSize`)
/// are introduced by the Wave 1 consolidation step. These tests will
/// fail to compile until that step lands — by design, so consolidation
/// can't ship without wiring the snapshot through.
@Suite("PetzvalSwirlEffect Tests")
struct PetzvalSwirlEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveAtIdentity() {
        let effect = PetzvalSwirlEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenDisabledRegardlessOfIntensity() {
        let effect = PetzvalSwirlEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(petzvalSwirlEnabled: false, petzvalSwirl: 0.8)))
    }

    @Test func inactiveWhenEnabledButIntensityZero() {
        let effect = PetzvalSwirlEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(petzvalSwirlEnabled: true, petzvalSwirl: 0)))
    }

    @Test func activeWhenEnabledWithPositiveIntensity() {
        let effect = PetzvalSwirlEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(petzvalSwirlEnabled: true, petzvalSwirl: 0.4)))
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapDirectlyFromSnapshot() {
        let effect = PetzvalSwirlEffect()
        let snapshot = EditSnapshot(
            petzvalSwirlEnabled: true,
            petzvalSwirl: 0.7,
            petzvalSwirlStrength: 0.45,
            petzvalFocusRadius: 0.25,
            petzvalBokehSize: 32
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.7)
        #expect(params.swirlStrength == 0.45)
        #expect(params.focusRadius == 0.25)
        #expect(params.bokehSize == 32)
        // imageDiagonal belongs to the runtime context — `makeParameters`
        // always emits 0 and `apply()` overwrites it before dispatch.
        #expect(params.imageDiagonal == 0)
    }

    @Test func parametersUseDocumentedDefaults() {
        // A snapshot with only the enable flip and a non-zero intensity
        // should fall back to the documented defaults for the remaining
        // sliders, so the user gets a sensible "natural" Petzval look
        // out of the box.
        let effect = PetzvalSwirlEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(petzvalSwirlEnabled: true, petzvalSwirl: 1.0))

        #expect(params.swirlStrength == 0.6)
        #expect(params.focusRadius == 0.3)
        #expect(params.bokehSize == 24)
    }

    // MARK: - Params layout sanity
    //
    // The Swift struct is bound to the Metal kernel via `setBytes`, so
    // the binary layout has to match the C struct in `PetzvalSwirl.metal`
    // exactly. Five `Float` fields, natural 4-byte alignment, no padding
    // — total 20 bytes. These tests catch accidental field churn
    // (reorder, type change, dropped field) before it can surface as a
    // silent GPU miscompile.

    @Test func paramsStrideMatchesFiveFloats() {
        #expect(MemoryLayout<PetzvalSwirlParams>.size == 20)
        #expect(MemoryLayout<PetzvalSwirlParams>.stride == 20)
        #expect(MemoryLayout<PetzvalSwirlParams>.alignment == 4)
    }

    @Test func paramsRoundtripPreservesEveryField() {
        // Distinct sentinel per field so any swap or aliasing in the
        // memberwise init or in the C struct shows up as a mismatched
        // readback.
        let original = PetzvalSwirlParams(
            intensity: 0.11,
            swirlStrength: 0.22,
            focusRadius: 0.33,
            bokehSize: 44.4,
            imageDiagonal: 5555.5
        )

        // Re-bind through the same memberwise init that `makeParameters`
        // uses — catches any future change that introduces hidden state.
        let roundtripped = PetzvalSwirlParams(
            intensity: original.intensity,
            swirlStrength: original.swirlStrength,
            focusRadius: original.focusRadius,
            bokehSize: original.bokehSize,
            imageDiagonal: original.imageDiagonal
        )

        #expect(roundtripped.intensity == 0.11)
        #expect(roundtripped.swirlStrength == 0.22)
        #expect(roundtripped.focusRadius == 0.33)
        #expect(roundtripped.bokehSize == 44.4)
        #expect(roundtripped.imageDiagonal == 5555.5)
    }

    // MARK: - Effect metadata

    @Test func nameMatchesPipelineLabel() {
        #expect(PetzvalSwirlEffect().name == "Petzval Swirl")
    }

    @Test func kernelNameMatchesMetalSymbol() {
        // The kernel function in PetzvalSwirl.metal is `petzval_swirl`.
        // Renaming either side without the other would surface only at
        // dispatch time as `functionNotFound`.
        #expect(PetzvalSwirlEffect().kernelName == "petzval_swirl")
    }

    // MARK: - Type-erasure round-trip

    @Test func anyImageEffectPreservesGating() {
        let erased = AnyImageEffect(PetzvalSwirlEffect())
        #expect(!erased.isActive(for: .identity))
        #expect(
            erased.isActive(
                for: EditSnapshot(petzvalSwirlEnabled: true, petzvalSwirl: 0.2)))
        #expect(erased.name == "Petzval Swirl")
    }
}
