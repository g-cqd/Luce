import Testing

@testable import Luce

/// Coverage:
///  - `isActive` matrix across the enable flag and master intensity.
///  - `makeParameters` 1:1 mapping from snapshot fields to the
///    `SabattierParams` struct fed to Metal.
///  - Params layout sanity — guards against silent drift between the Swift
///    struct and the matching `SabattierParams` in `Sabattier.metal`.
///
/// Snapshot field plumbing (`snapshot.sabattier*`) lands in the
/// consolidation step. These tests reference the post-consolidation
/// field shape so the effect is exercised end-to-end the moment the
/// snapshot fields exist.
@Suite("SabattierEffect Tests")
struct SabattierEffectTests {
    // MARK: - isActive Matrix

    @Test func sabattierInactiveAtIdentity() {
        let effect = SabattierEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func sabattierInactiveWhenDisabled() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: false,
            sabattier: 0.8
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func sabattierInactiveWhenZero() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func sabattierActiveWhenEnabledWithIntensity() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.5
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - makeParameters Mapping

    @Test func sabattierParametersMapIntensityFromSnapshot() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.42
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.intensity == 0.42)
    }

    @Test func sabattierParametersMapReverseThresholdFromSnapshot() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.5,
            sabattierReverseThreshold: 0.7
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.reverseThreshold == 0.7)
    }

    @Test func sabattierParametersMapReverseStrengthFromSnapshot() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.5,
            sabattierReverseStrength: 0.85
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.reverseStrength == 0.85)
    }

    @Test func sabattierParametersMapEdgeThresholdFromSnapshot() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.5,
            sabattierEdgeThreshold: 0.12
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.edgeThreshold == 0.12)
    }

    @Test func sabattierParametersMapEdgeBoostFromSnapshot() {
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.5,
            sabattierEdgeBoost: 1.4
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.edgeBoost == 1.4)
    }

    @Test func sabattierParametersLeaveImageDiagonalZero() {
        // `imageDiagonal` is populated inside apply() once the
        // EffectContext is in scope; the bare makeParameters call must
        // leave it at 0 so the pipeline can't accidentally dispatch with
        // a pre-baked sampling stride.
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 0.5
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.imageDiagonal == 0)
    }

    @Test func sabattierParametersPickUpSnapshotDefaults() {
        // Confirms the documented default fan-out lands in params
        // correctly. Defaults match the Wave 5 plan: reverseThreshold 0.6,
        // reverseStrength 0.7, edgeThreshold 0.05, edgeBoost 0.5.
        let effect = SabattierEffect()
        let snapshot = EditSnapshot(
            sabattierEnabled: true,
            sabattier: 1.0
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.reverseThreshold == 0.6)
        #expect(params.reverseStrength == 0.7)
        #expect(params.edgeThreshold == 0.05)
        #expect(params.edgeBoost == 0.5)
    }

    // MARK: - Params Layout Sanity

    @Test func sabattierParamsHaveExpectedStride() {
        // 6 × Float, no SIMD members, no alignment holes — tight 24 B.
        // Matches the SabattierParams Metal struct layout in
        // Sabattier.metal. If this changes, the Metal struct must change
        // in lockstep or the kernel will read garbage.
        let expected = MemoryLayout<Float>.size * 6
        #expect(MemoryLayout<SabattierParams>.size == expected)
        #expect(MemoryLayout<SabattierParams>.stride == expected)
    }

    @Test func sabattierParamsAreBitwiseCopyable() {
        // Compile-time check: `BitwiseCopyable` is required for safe
        // Metal `setBytes` binding. The generic constraint below fails
        // to type-check if the conformance ever regresses.
        func requireBitwiseCopyable<P: BitwiseCopyable>(_: P.Type) {}
        requireBitwiseCopyable(SabattierParams.self)
    }

    // MARK: - Effect Identity

    @Test func sabattierEffectNameIsStable() {
        let effect = SabattierEffect()
        #expect(effect.name == "Sabattier")
    }
}
