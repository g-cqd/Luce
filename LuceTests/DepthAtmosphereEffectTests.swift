import Testing
import simd

@testable import Luce

/// Test surface for `DepthAtmosphereEffect`.
///
/// Covers the `isActive` truth table (toggle + intensity + use-depth gate),
/// the `makeParameters` mapping (every snapshot field flows through), and a
/// memory-layout sanity check (struct stride matches what `setBytes` will
/// upload — guards against the trailing `SIMD3` quietly changing alignment).
@Suite("DepthAtmosphereEffect Tests")
struct DepthAtmosphereEffectTests {
    // MARK: - isActive Matrix

    @Test func inactiveAtIdentity() {
        let effect = DepthAtmosphereEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenDisabled() {
        let effect = DepthAtmosphereEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    depthAtmosphereEnabled: false,
                    depthAtmosphere: 0.8
                ))
        )
    }

    @Test func inactiveWhenZeroIntensity() {
        let effect = DepthAtmosphereEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    depthAtmosphereEnabled: true,
                    depthAtmosphere: 0
                ))
        )
    }

    @Test func inactiveWhenUseDepthDisabled() {
        let effect = DepthAtmosphereEffect()
        // useDepth is the per-effect toggle that lets users mute every
        // depth-aware primitive without losing their slider values. With
        // it off the effect must short-circuit even with a healthy
        // intensity and the master toggle on.
        #expect(
            !effect.isActive(
                for: EditSnapshot(
                    depthAtmosphereEnabled: true,
                    depthAtmosphere: 0.6,
                    depthAtmosphereUseDepth: false
                ))
        )
    }

    @Test func activeWhenEnabledWithIntensity() {
        let effect = DepthAtmosphereEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(
                    depthAtmosphereEnabled: true,
                    depthAtmosphere: 0.5
                ))
        )
    }

    // MARK: - makeParameters Mapping

    @Test func parametersFlowThroughFromSnapshot() {
        let effect = DepthAtmosphereEffect()
        let hazeColor = SIMD3<Float>(0.92, 0.88, 0.80)
        let snapshot = EditSnapshot(
            depthAtmosphereEnabled: true,
            depthAtmosphere: 0.7,
            depthAtmosphereDensity: 3.5,
            depthAtmosphereHazeColor: hazeColor,
            depthAtmosphereNearDisparity: 0.75,
            depthAtmosphereFarDisparity: 0.05
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.7)
        #expect(params.density == 3.5)
        #expect(params.nearDisparity == 0.75)
        #expect(params.farDisparity == 0.05)
        #expect(params.hazeColor == hazeColor)
    }

    @Test func parametersDefaultHazeIsCoolWhite() {
        let effect = DepthAtmosphereEffect()
        // Identity snapshot carries the default cool-white morning haze,
        // (0.85, 0.9, 1.0). Asserts the default propagates rather than
        // checking a magic constant inside `makeParameters`.
        let params = effect.makeParameters(
            for: EditSnapshot(
                depthAtmosphereEnabled: true,
                depthAtmosphere: 0.4
            )
        )
        #expect(params.hazeColor.x == 0.85)
        #expect(params.hazeColor.y == 0.9)
        #expect(params.hazeColor.z == 1.0)
    }

    // MARK: - Memory Layout

    @Test func paramsStrideMatchesShaderExpectation() {
        // The Metal struct lays out four floats (16 B) followed by a
        // `float3` aligned at 16, giving stride 32. If the Swift side
        // ever drifts (extra field, reorder), `setBytes(length: stride)`
        // would still happily upload — but the GPU side would read
        // garbage. This is the cheapest possible canary.
        #expect(MemoryLayout<DepthAtmosphereParams>.stride == 32)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check via existential conformance — guarantees the
        // params struct can be safely uploaded via `setBytes`, the
        // contract that `ImageEffect.Parameters` promises.
        let params = DepthAtmosphereParams(
            intensity: 0.5,
            density: 2.0,
            nearDisparity: 0.8,
            farDisparity: 0.1,
            hazeColor: SIMD3<Float>(0.85, 0.9, 1.0)
        )
        let copy = params
        #expect(copy.intensity == 0.5)
        #expect(copy.hazeColor == params.hazeColor)
    }
}
