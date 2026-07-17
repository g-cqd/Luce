import Testing

@testable import Luce

/// Coverage:
///  - `isActive` matrix across the enable flag, master intensity, and the
///    three artifact densities (effect must skip the dispatch entirely when
///    none of them would contribute).
///  - `makeParameters` 1:1 mapping from snapshot fields to the
///    `DustHairScratchesParams` struct fed to Metal.
///  - Params layout sanity — guards against silent drift between the Swift
///    struct and the matching `DustHairScratchesParams` in
///    `DustHairScratches.metal`.
@Suite("DustHairScratches Effect Tests")
struct DustHairScratchesEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveOnIdentitySnapshot() {
        let effect = DustHairScratchesEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenEnableFlagOff() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: false,
            dustHairScratches: 0.8,
            dustDensity: 0.5,
            hairCount: 0.5,
            scratchCount: 0.5
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func inactiveWhenIntensityZero() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0,
            dustDensity: 0.5,
            hairCount: 0.5,
            scratchCount: 0.5
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func inactiveWhenAllDensitiesZero() {
        // Enabled and non-zero master intensity, but no artifact would
        // ever be drawn — the kernel would be a no-op so we skip dispatch.
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.5,
            dustDensity: 0,
            hairCount: 0,
            scratchCount: 0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func activeWhenOnlyDustDensityNonZero() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.5,
            dustDensity: 0.3,
            hairCount: 0,
            scratchCount: 0
        )
        #expect(effect.isActive(for: snapshot))
    }

    @Test func activeWhenOnlyHairCountNonZero() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.5,
            dustDensity: 0,
            hairCount: 0.2,
            scratchCount: 0
        )
        #expect(effect.isActive(for: snapshot))
    }

    @Test func activeWhenOnlyScratchCountNonZero() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.5,
            dustDensity: 0,
            hairCount: 0,
            scratchCount: 0.1
        )
        #expect(effect.isActive(for: snapshot))
    }

    @Test func activeWhenAllDensitiesNonZero() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.7,
            dustDensity: 0.3,
            hairCount: 0.2,
            scratchCount: 0.1
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapFromSnapshot() {
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.6,
            dustDensity: 0.42,
            hairCount: 0.18,
            scratchCount: 0.07,
            artifactPolarity: -0.5,
            dustHairScratchesSeed: 9999
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.6)
        #expect(params.dustDensity == 0.42)
        #expect(params.hairCount == 0.18)
        #expect(params.scratchCount == 0.07)
        #expect(params.artifactPolarity == -0.5)
        #expect(params.seed == 9999)
        // `imageDiagonal` is populated by `apply` — `makeParameters`
        // returns zero so callers can spot misuse easily.
        #expect(params.imageDiagonal == 0)
    }

    @Test func parametersPickUpSnapshotDefaults() {
        // Confirms the documented default fan-out lands in params correctly.
        let effect = DustHairScratchesEffect()
        let snapshot = EditSnapshot(
            dustHairScratchesEnabled: true,
            dustHairScratches: 1.0
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.dustDensity == 0.3)
        #expect(params.hairCount == 0.2)
        #expect(params.scratchCount == 0.1)
        #expect(params.artifactPolarity == -1.0)
        #expect(params.seed == 5678)
    }

    // MARK: - Params layout sanity

    @Test func paramsStrideIsStableForMetalBinding() {
        // 5 Float + 1 UInt32 + 1 Float = 7 × 4 = 28 bytes. `BitwiseCopyable`
        // gives us tight packing, so stride should equal size.
        let expected = MemoryLayout<Float>.size * 6 + MemoryLayout<UInt32>.size
        #expect(MemoryLayout<DustHairScratchesParams>.size == expected)
        #expect(MemoryLayout<DustHairScratchesParams>.stride == expected)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check: if `DustHairScratchesParams` ever loses its
        // `BitwiseCopyable` conformance the `setBytes` binding in `apply`
        // becomes unsound, and this declaration stops compiling.
        func requireBitwiseCopyable<P: BitwiseCopyable>(_: P.Type) {}
        requireBitwiseCopyable(DustHairScratchesParams.self)
    }

    // MARK: - Effect identity

    @Test func effectNameIsStable() {
        let effect = DustHairScratchesEffect()
        #expect(effect.name == "Dust / Hair / Scratches")
    }
}
