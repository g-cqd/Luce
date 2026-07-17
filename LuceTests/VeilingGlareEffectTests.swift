import Testing
import simd

@testable import Luce

@Suite("VeilingGlareEffect Tests")
struct VeilingGlareEffectTests {
    // MARK: - isActive Matrix

    @Test func veilingGlareInactiveAtIdentity() {
        let effect = VeilingGlareEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func veilingGlareInactiveWhenDisabled() {
        let effect = VeilingGlareEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(veilingGlareEnabled: false, veilingGlare: 0.8)
            )
        )
    }

    @Test func veilingGlareInactiveWhenZero() {
        let effect = VeilingGlareEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(veilingGlareEnabled: true, veilingGlare: 0)
            )
        )
    }

    @Test func veilingGlareActiveWhenEnabledWithIntensity() {
        let effect = VeilingGlareEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(veilingGlareEnabled: true, veilingGlare: 0.5)
            )
        )
    }

    // MARK: - makeParameters Mapping

    @Test func veilingGlareParametersMapIntensityFromSnapshot() {
        let effect = VeilingGlareEffect()
        let snapshot = EditSnapshot(veilingGlareEnabled: true, veilingGlare: 0.42)
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.42)
    }

    @Test func veilingGlareParametersLeaveBlurRadiusZero() {
        let effect = VeilingGlareEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(veilingGlareEnabled: true, veilingGlare: 0.5)
        )

        // blurRadius is populated inside apply() once imageDiagonal is
        // known; the bare makeParameters call must leave it at 0 so the
        // pipeline can't accidentally dispatch with a pre-baked radius.
        #expect(params.blurRadius == 0)
    }

    @Test func veilingGlareParametersMapBlurRatioFromSnapshot() {
        let effect = VeilingGlareEffect()
        let snapshot = EditSnapshot(
            veilingGlareEnabled: true,
            veilingGlare: 0.5,
            veilingGlareBlurRatio: 0.045
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.blurRatio == 0.045)
    }

    @Test func veilingGlareParametersMapTintFromSnapshot() {
        let effect = VeilingGlareEffect()
        let tint = SIMD3<Float>(0.95, 0.88, 0.72)
        let snapshot = EditSnapshot(
            veilingGlareEnabled: true,
            veilingGlare: 0.5,
            veilingGlareTint: tint
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.tint.x == tint.x)
        #expect(params.tint.y == tint.y)
        #expect(params.tint.z == tint.z)
    }

    @Test func veilingGlareParametersMapContrastReductionFromSnapshot() {
        let effect = VeilingGlareEffect()
        let snapshot = EditSnapshot(
            veilingGlareEnabled: true,
            veilingGlare: 0.5,
            veilingGlareContrastReduction: 0.8
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.contrastReduction == 0.8)
    }

    // MARK: - Params Layout Sanity

    @Test func veilingGlareParamsHaveExpectedStride() {
        // intensity + blurRadius + blurRatio = 3 floats (12 B), then 4 B
        // padding to align SIMD3<Float> tint to 16 B. tint occupies 16 B
        // (SIMD3<Float> stride). contrastReduction adds 4 B at offset 32,
        // then 12 B trailing padding for the 16 B struct alignment ->
        // 48 B total. Matches the VeilingGlareParams Metal struct layout.
        #expect(MemoryLayout<VeilingGlareParams>.stride == 48)
    }

    @Test func veilingGlareParamsAreBitwiseCopyable() {
        // Compile-time check: `BitwiseCopyable` is required for safe Metal
        // `setBytes` binding. Constructing a value through the generic helper
        // below would fail to type-check if the conformance were missing.
        let value = VeilingGlareParams(
            intensity: 0.5,
            blurRadius: 60,
            blurRatio: 0.03,
            tint: SIMD3<Float>(1.0, 0.95, 0.85),
            contrastReduction: 0.5
        )
        requireBitwiseCopyable(value)
    }

    // MARK: - Helpers

    private func requireBitwiseCopyable<T: BitwiseCopyable>(_: T) {}
}
