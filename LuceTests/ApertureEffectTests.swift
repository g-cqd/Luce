import Testing
import simd

@testable import Luce

/// Behavioural contract for `ApertureEffect`.
///
/// Tests intentionally exercise only what the effect can promise
/// without a GPU round-trip: gating (`isActive`), snapshot → params
/// mapping, binary layout of the constant-buffer struct shared with
/// the Metal kernel, and stability of the `BokehShape` wire format.
/// Pixel-correctness lives in the Metal regression suite that runs
/// against golden output textures.
///
/// Snapshot fields (`apertureEnabled`, `aperture`, `apertureValue`,
/// `apertureFocusDisparity`, `apertureTransitionRange`, `apertureShape`,
/// `apertureHighlightBoost`, `apertureSwirlAmount`, `apertureUseDepth`)
/// were introduced by the Wave 2 consolidation step. The per-effect
/// `apertureAllowAIFallback` toggle was removed in the Track A
/// depth-wiring pass — `ApertureEffect` requires real captured
/// disparity and no longer ships a gradient fallback path.
@Suite("ApertureEffect Tests")
struct ApertureEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveAtIdentity() {
        let effect = ApertureEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenDisabled() {
        let effect = ApertureEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    apertureEnabled: false,
                    aperture: 0.8,
                    apertureValue: 0.5
                )
            )
        )
    }

    @Test func inactiveWhenIntensityZero() {
        let effect = ApertureEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    apertureEnabled: true,
                    aperture: 0,
                    apertureValue: 0.5
                )
            )
        )
    }

    @Test func inactiveWhenApertureSliderZero() {
        // aperture (intensity) > 0 isn't enough — the aperture slider
        // controls the CoC scale, and a zero slider means no defocus
        // regardless of the wet/dry mix. Gate both so the effect
        // short-circuits at zero GPU cost in that degenerate case.
        let effect = ApertureEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    apertureEnabled: true,
                    aperture: 0.5,
                    apertureValue: 0
                )
            )
        )
    }

    @Test func activeWhenEnabledWithBothNonZero() {
        let effect = ApertureEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(
                    apertureEnabled: true,
                    aperture: 0.4,
                    apertureValue: 0.5
                )
            )
        )
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapDirectlyFromSnapshot() {
        let effect = ApertureEffect()
        let snapshot = EditSnapshot(
            apertureEnabled: true,
            aperture: 0.7,
            apertureValue: 0.42,
            apertureFocusDisparity: 0.33,
            apertureTransitionRange: 0.2,
            apertureShape: .hexagonal,
            apertureHighlightBoost: 2.5,
            apertureSwirlAmount: 0.8
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.7)
        #expect(params.aperture == 0.42)
        #expect(params.focusDisparity == 0.33)
        #expect(params.transitionRange == 0.2)
        #expect(params.shape == BokehShape.hexagonal.rawValue)
        #expect(params.highlightBoost == 2.5)
        #expect(params.swirlAmount == 0.8)
        #expect(params.maxRadius == 64)
        // imageDiagonal belongs to the runtime context — `makeParameters`
        // always emits 0 and `apply()` overwrites it before dispatch.
        #expect(params.imageDiagonal == 0)
    }

    @Test func parametersUseDocumentedDefaults() {
        // Snapshot with only the enable flip + non-zero intensity should
        // fall back to documented defaults for the remaining sliders so
        // a "natural" bokeh look ships out of the box.
        let effect = ApertureEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(
                apertureEnabled: true,
                aperture: 1.0,
                apertureValue: 0.5
            )
        )

        #expect(params.focusDisparity == 0.5)
        #expect(params.transitionRange == 0.15)
        #expect(params.shape == BokehShape.circular.rawValue)
        #expect(params.highlightBoost == 1.5)
        #expect(params.swirlAmount == 0.5)
    }

    @Test func parametersClampTransitionRangeToFloor() {
        // The CoC kernel divides by transitionRange, so we clamp to a
        // floor in makeParameters to keep the division well-conditioned
        // even if the slider is dragged to zero.
        let effect = ApertureEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(
                apertureEnabled: true,
                aperture: 0.5,
                apertureValue: 0.5,
                apertureTransitionRange: 0.0
            )
        )

        #expect(params.transitionRange >= 0.01)
    }

    @Test func parametersMaxRadiusIsConstant() {
        // maxRadius is a baked optical constant, not user-exposed (the
        // gather kernel already caps tap count, so exposing it would
        // create a mismatch between the slider and the actual blur).
        let effect = ApertureEffect()
        let params1 = effect.makeParameters(
            for: EditSnapshot(
                apertureEnabled: true,
                aperture: 0.5,
                apertureValue: 0.5
            )
        )
        let params2 = effect.makeParameters(
            for: EditSnapshot(
                apertureEnabled: true,
                aperture: 1.0,
                apertureValue: 1.0,
                apertureShape: .annular
            )
        )
        #expect(params1.maxRadius == 64)
        #expect(params2.maxRadius == 64)
    }

    // MARK: - BokehShape enum stability
    //
    // Raw values are part of the Metal shader contract — the gather
    // kernel switches on them. These tests pin the wire format so a
    // reorder can't silently break the GPU side.

    @Test func bokehShapeRawValuesAreStable() {
        #expect(BokehShape.circular.rawValue == 0)
        #expect(BokehShape.hexagonal.rawValue == 1)
        #expect(BokehShape.octagonal.rawValue == 2)
        #expect(BokehShape.catEye.rawValue == 3)
        #expect(BokehShape.annular.rawValue == 4)
        #expect(BokehShape.swirly.rawValue == 5)
    }

    @Test func bokehShapeAllCasesCoversSixShapes() {
        #expect(BokehShape.allCases.count == 6)
    }

    @Test func bokehShapeIsRoundTripCodable() {
        for shape in BokehShape.allCases {
            let decoded = BokehShape(rawValue: shape.rawValue)
            #expect(decoded == shape)
        }
    }

    @Test func bokehShapeDisplayNamesAreUserVisible() {
        // Spot-check that the picker labels are non-empty and
        // distinguishable; the UI layer reads these directly.
        let names = Set(BokehShape.allCases.map(\.displayName))
        #expect(names.count == 6)
        #expect(!names.contains(""))
    }

    // MARK: - Params layout sanity
    //
    // The Swift struct is bound to the Metal kernel via `setBytes`, so
    // the binary layout has to match the C struct in `Aperture.metal`
    // exactly. 8 × Float + 1 × UInt32 = 9 × 4 = 36 bytes, natural
    // 4-byte alignment, no padding.

    @Test func paramsStrideMatchesNineWords() {
        #expect(MemoryLayout<ApertureParams>.size == 36)
        #expect(MemoryLayout<ApertureParams>.stride == 36)
        #expect(MemoryLayout<ApertureParams>.alignment == 4)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check: `BitwiseCopyable` is required for safe
        // Metal `setBytes` binding. Constructing through the generic
        // helper would fail to type-check if the conformance were
        // missing.
        let value = ApertureParams(
            intensity: 0.5,
            aperture: 0.5,
            focusDisparity: 0.5,
            transitionRange: 0.15,
            shape: BokehShape.circular.rawValue,
            highlightBoost: 1.5,
            maxRadius: 64,
            swirlAmount: 0.5,
            imageDiagonal: 0
        )
        requireBitwiseCopyable(value)
    }

    @Test func paramsRoundtripPreservesEveryField() {
        // Distinct sentinel per field so any swap or aliasing in the
        // memberwise init or in the C struct shows up as a mismatched
        // readback. Catches the easy-to-miss case where two Float
        // fields with similar semantic ranges get accidentally
        // transposed during a refactor.
        let original = ApertureParams(
            intensity: 0.11,
            aperture: 0.22,
            focusDisparity: 0.33,
            transitionRange: 0.44,
            shape: 5,
            highlightBoost: 1.66,
            maxRadius: 77.0,
            swirlAmount: 0.88,
            imageDiagonal: 9999.0
        )

        let roundtripped = ApertureParams(
            intensity: original.intensity,
            aperture: original.aperture,
            focusDisparity: original.focusDisparity,
            transitionRange: original.transitionRange,
            shape: original.shape,
            highlightBoost: original.highlightBoost,
            maxRadius: original.maxRadius,
            swirlAmount: original.swirlAmount,
            imageDiagonal: original.imageDiagonal
        )

        #expect(roundtripped.intensity == 0.11)
        #expect(roundtripped.aperture == 0.22)
        #expect(roundtripped.focusDisparity == 0.33)
        #expect(roundtripped.transitionRange == 0.44)
        #expect(roundtripped.shape == 5)
        #expect(roundtripped.highlightBoost == 1.66)
        #expect(roundtripped.maxRadius == 77.0)
        #expect(roundtripped.swirlAmount == 0.88)
        #expect(roundtripped.imageDiagonal == 9999.0)
    }

    // MARK: - Effect metadata

    @Test func nameMatchesPipelineLabel() {
        #expect(ApertureEffect().name == "Aperture")
    }

    // MARK: - Type-erasure round-trip

    @Test func anyImageEffectPreservesGating() {
        let erased = AnyImageEffect(ApertureEffect())
        #expect(!erased.isActive(for: .identity))
        #expect(
            erased.isActive(
                for: EditSnapshot(
                    apertureEnabled: true,
                    aperture: 0.4,
                    apertureValue: 0.5
                )
            )
        )
        #expect(erased.name == "Aperture")
    }

    // MARK: - Helpers

    private func requireBitwiseCopyable<T: BitwiseCopyable>(_: T) {}
}
