import Testing
import simd

@testable import Luce

@Suite("AnamorphicFlareEffect Tests")
struct AnamorphicFlareEffectTests {
    // MARK: - isActive Matrix

    @Test func anamorphicInactiveAtIdentity() {
        let effect = AnamorphicFlareEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func anamorphicInactiveWhenDisabled() {
        let effect = AnamorphicFlareEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(anamorphicEnabled: false, anamorphic: 0.8)
            )
        )
    }

    @Test func anamorphicInactiveWhenZero() {
        let effect = AnamorphicFlareEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(anamorphicEnabled: true, anamorphic: 0)
            )
        )
    }

    @Test func anamorphicActiveWhenEnabledWithIntensity() {
        let effect = AnamorphicFlareEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(anamorphicEnabled: true, anamorphic: 0.5)
            )
        )
    }

    // MARK: - makeParameters Mapping

    @Test func anamorphicParametersMapIntensityFromSnapshot() {
        let effect = AnamorphicFlareEffect()
        let snapshot = EditSnapshot(anamorphicEnabled: true, anamorphic: 0.42)
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.42)
    }

    @Test func anamorphicParametersUseFixedThreshold() {
        let effect = AnamorphicFlareEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(anamorphicEnabled: true, anamorphic: 0.5)
        )

        // Threshold is a baked-in cinematic constant, not user-exposed.
        #expect(params.threshold == 0.75)
    }

    @Test func anamorphicParametersLeaveStreakLengthZero() {
        let effect = AnamorphicFlareEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(anamorphicEnabled: true, anamorphic: 0.5)
        )

        // streakLength is populated inside apply() once imageDiagonal is
        // known; the bare makeParameters call must leave it at 0.
        #expect(params.streakLength == 0)
    }

    @Test func anamorphicParametersMapStreakRatioFromSnapshot() {
        let effect = AnamorphicFlareEffect()
        let snapshot = EditSnapshot(
            anamorphicEnabled: true,
            anamorphic: 0.5,
            anamorphicStreakRatio: 0.08
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.streakRatio == 0.08)
    }

    @Test func anamorphicParametersMapTintFromSnapshot() {
        let effect = AnamorphicFlareEffect()
        let tint = SIMD3<Float>(0.3, 0.6, 0.9)
        let snapshot = EditSnapshot(
            anamorphicEnabled: true,
            anamorphic: 0.5,
            anamorphicTint: tint
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.tint.x == tint.x)
        #expect(params.tint.y == tint.y)
        #expect(params.tint.z == tint.z)
    }

    // MARK: - Params Layout Sanity

    @Test func anamorphicParamsHaveExpectedStride() {
        // 4 floats (16 B) + SIMD3<Float> aligned to 16 B (16 B payload) = 32 B
        // total. Matches the AnamorphicFlareParams Metal struct layout.
        #expect(MemoryLayout<AnamorphicFlareParams>.stride == 32)
    }

    @Test func anamorphicParamsAreBitwiseCopyable() {
        // Compile-time check: `BitwiseCopyable` is required for safe Metal
        // `setBytes` binding. Constructing a value through the generic helper
        // below would fail to type-check if the conformance were missing.
        let value = AnamorphicFlareParams(
            intensity: 0.5,
            threshold: 0.75,
            streakLength: 100,
            streakRatio: 0.05,
            tint: SIMD3<Float>(0.4, 0.7, 1.0)
        )
        requireBitwiseCopyable(value)
    }

    // MARK: - Helpers

    private func requireBitwiseCopyable<T: BitwiseCopyable>(_: T) {}
}
