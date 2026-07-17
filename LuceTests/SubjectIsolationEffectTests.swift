import Testing

@testable import Luce

/// Behavioural contract for `SubjectIsolationEffect`.
///
/// Mirrors the `PetzvalSwirlEffectTests` shape: gating matrix,
/// snapshot → params mapping, and the binary layout of the constant-
/// buffer struct shared with the Metal kernel. Pixel-correctness lives
/// in the Metal regression suite that runs against golden output
/// textures.
///
/// Snapshot fields (`subjectIsolationEnabled`, `subjectIsolation`,
/// `subjectIsolationSubjectSat`, …) were introduced by the Wave 2
/// consolidation step. The per-effect `subjectIsolationAllowAIFallback`
/// toggle was removed in the Track A depth-wiring pass — Vision
/// fallback is now resolved once at install time in `EditorSession`
/// and the synthesised matte lands on `context.depthData.matte` so the
/// effect reads captured and synthesised mattes identically.
@Suite("SubjectIsolationEffect Tests")
struct SubjectIsolationEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveAtIdentity() {
        let effect = SubjectIsolationEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenDisabledRegardlessOfIntensity() {
        let effect = SubjectIsolationEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    subjectIsolationEnabled: false,
                    subjectIsolation: 0.8
                )
            )
        )
    }

    @Test func inactiveWhenEnabledButIntensityZero() {
        let effect = SubjectIsolationEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    subjectIsolationEnabled: true,
                    subjectIsolation: 0
                )
            )
        )
    }

    @Test func activeWhenEnabledWithPositiveIntensity() {
        let effect = SubjectIsolationEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(
                    subjectIsolationEnabled: true,
                    subjectIsolation: 0.4
                )
            )
        )
    }

    @Test func gatingIgnoresPerRegionSliders() {
        // The per-region grade sliders (saturation, exposure, hue) do
        // not gate activation — the master `subjectIsolation` slider is
        // the single source of truth. A user can dial every per-region
        // slider away from neutral but with master at zero we must
        // remain inactive (no GPU cost).
        let effect = SubjectIsolationEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    subjectIsolationEnabled: true,
                    subjectIsolation: 0,
                    subjectIsolationSubjectSat: 0.7,
                    subjectIsolationBackgroundSat: -0.7,
                    subjectIsolationSubjectExp: 1.5,
                    subjectIsolationBackgroundExp: -1.5,
                    subjectIsolationSubjectHue: 45,
                    subjectIsolationBackgroundHue: -45
                )
            )
        )
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapEveryFieldFromSnapshot() {
        // Distinct sentinel per field so any swap or aliasing in the
        // memberwise init shows up as a mismatched readback. All fields
        // pulled from the snapshot — no value belongs to the runtime
        // context, so there is no `0` placeholder to assert (unlike
        // `imageDiagonal` in PetzvalSwirl / Halation).
        let effect = SubjectIsolationEffect()
        let snapshot = EditSnapshot(
            subjectIsolationEnabled: true,
            subjectIsolation: 0.71,
            subjectIsolationSubjectSat: 0.32,
            subjectIsolationBackgroundSat: -0.63,
            subjectIsolationSubjectExp: 0.94,
            subjectIsolationBackgroundExp: -0.25,
            subjectIsolationSubjectHue: 12,
            subjectIsolationBackgroundHue: -47,
            subjectIsolationFeather: 0.18,
            subjectIsolationInvert: 1
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.71)
        #expect(params.subjectSaturation == 0.32)
        #expect(params.backgroundSaturation == -0.63)
        #expect(params.subjectExposure == 0.94)
        #expect(params.backgroundExposure == -0.25)
        #expect(params.subjectHueShift == 12)
        #expect(params.backgroundHueShift == -47)
        #expect(params.feather == 0.18)
        #expect(params.invert == 1)
    }

    @Test func parametersUseDocumentedDefaults() {
        // A snapshot with only the enable flip and a non-zero intensity
        // should fall back to the documented defaults for the remaining
        // sliders, so the user gets a sensible "subject pop" look out
        // of the box — subject untouched, background pulled toward
        // greyscale, soft feather to handle hard mattes.
        let effect = SubjectIsolationEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(
                subjectIsolationEnabled: true,
                subjectIsolation: 1.0
            )
        )

        #expect(params.subjectSaturation == 0)
        #expect(params.backgroundSaturation == -0.5)
        #expect(params.subjectExposure == 0)
        #expect(params.backgroundExposure == 0)
        #expect(params.subjectHueShift == 0)
        #expect(params.backgroundHueShift == 0)
        #expect(params.feather == 0.1)
        #expect(params.invert == 0)
    }

    @Test func parametersPassInvertFlagThrough() {
        // `invert` is the only Float-encoded boolean on the struct;
        // verify it isn't dropped or coerced by the mapping.
        let effect = SubjectIsolationEffect()
        let off = effect.makeParameters(
            for: EditSnapshot(
                subjectIsolationEnabled: true,
                subjectIsolation: 0.5,
                subjectIsolationInvert: 0
            )
        )
        let on = effect.makeParameters(
            for: EditSnapshot(
                subjectIsolationEnabled: true,
                subjectIsolation: 0.5,
                subjectIsolationInvert: 1
            )
        )
        #expect(off.invert == 0)
        #expect(on.invert == 1)
    }

    // MARK: - Params layout sanity
    //
    // The Swift struct is bound to the Metal kernel via `setBytes`, so
    // the binary layout has to match the C struct in `SubjectIsolation.metal`
    // exactly. Nine `Float` fields, natural 4-byte alignment, no padding —
    // total 36 bytes. These tests catch accidental field churn (reorder,
    // type change, dropped field) before it can surface as a silent GPU
    // miscompile.

    @Test func paramsStrideMatchesNineFloats() {
        #expect(MemoryLayout<SubjectIsolationParams>.size == 36)
        #expect(MemoryLayout<SubjectIsolationParams>.stride == 36)
        #expect(MemoryLayout<SubjectIsolationParams>.alignment == 4)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check: `BitwiseCopyable` is required for safe
        // Metal `setBytes` binding. Constructing a value through the
        // generic helper below would fail to type-check if the
        // conformance were missing.
        let value = SubjectIsolationParams(
            intensity: 0.5,
            subjectSaturation: 0.1,
            backgroundSaturation: -0.5,
            subjectExposure: 0.25,
            backgroundExposure: -0.25,
            subjectHueShift: 10,
            backgroundHueShift: -10,
            feather: 0.1,
            invert: 0
        )
        requireBitwiseCopyable(value)
    }

    @Test func paramsRoundtripPreservesEveryField() {
        // Re-bind through the same memberwise init that `makeParameters`
        // uses — catches any future change that introduces hidden state.
        let original = SubjectIsolationParams(
            intensity: 0.11,
            subjectSaturation: 0.22,
            backgroundSaturation: -0.33,
            subjectExposure: 0.44,
            backgroundExposure: -0.55,
            subjectHueShift: 66,
            backgroundHueShift: -77,
            feather: 0.18,
            invert: 1
        )
        let roundtripped = SubjectIsolationParams(
            intensity: original.intensity,
            subjectSaturation: original.subjectSaturation,
            backgroundSaturation: original.backgroundSaturation,
            subjectExposure: original.subjectExposure,
            backgroundExposure: original.backgroundExposure,
            subjectHueShift: original.subjectHueShift,
            backgroundHueShift: original.backgroundHueShift,
            feather: original.feather,
            invert: original.invert
        )
        #expect(roundtripped.intensity == 0.11)
        #expect(roundtripped.subjectSaturation == 0.22)
        #expect(roundtripped.backgroundSaturation == -0.33)
        #expect(roundtripped.subjectExposure == 0.44)
        #expect(roundtripped.backgroundExposure == -0.55)
        #expect(roundtripped.subjectHueShift == 66)
        #expect(roundtripped.backgroundHueShift == -77)
        #expect(roundtripped.feather == 0.18)
        #expect(roundtripped.invert == 1)
    }

    // MARK: - Effect metadata

    @Test func nameMatchesPipelineLabel() {
        #expect(SubjectIsolationEffect().name == "Subject Isolation")
    }

    @Test func kernelNameMatchesMetalSymbol() {
        // The kernel function in SubjectIsolation.metal is
        // `subject_isolation`. Renaming either side without the other
        // would surface only at dispatch time as `functionNotFound`.
        #expect(SubjectIsolationEffect().kernelName == "subject_isolation")
    }

    // MARK: - Type-erasure round-trip

    @Test func anyImageEffectPreservesGating() {
        let erased = AnyImageEffect(SubjectIsolationEffect())
        #expect(!erased.isActive(for: .identity))
        #expect(
            erased.isActive(
                for: EditSnapshot(
                    subjectIsolationEnabled: true,
                    subjectIsolation: 0.2
                )
            )
        )
        #expect(erased.name == "Subject Isolation")
    }

    // MARK: - Helpers

    private func requireBitwiseCopyable<T: BitwiseCopyable>(_: T) {}
}
