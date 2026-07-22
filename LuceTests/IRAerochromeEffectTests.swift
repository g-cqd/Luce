import Testing

@testable import Luce

@Suite("IRAerochromeEffect")
struct IRAerochromeEffectTests {
    // MARK: - isActive matrix

    @Test("Effect is inactive for an identity snapshot")
    func inactiveAtIdentity() {
        let effect = IRAerochromeEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test("Effect is inactive when disabled, even with non-zero intensity")
    func inactiveWhenDisabled() {
        let effect = IRAerochromeEffect()
        let snapshot = EditSnapshot(
            irAerochromeEnabled: false,
            irAerochrome: 0.8
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Effect is inactive when enabled but intensity is zero")
    func inactiveAtZeroIntensity() {
        let effect = IRAerochromeEffect()
        let snapshot = EditSnapshot(
            irAerochromeEnabled: true,
            irAerochrome: 0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Effect is active when enabled with a positive intensity")
    func activeWhenEnabledWithIntensity() {
        let effect = IRAerochromeEffect()
        let snapshot = EditSnapshot(
            irAerochromeEnabled: true,
            irAerochrome: 0.5
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - Parameter mapping

    @Test("makeParameters mirrors the snapshot field-for-field")
    func parametersMirrorSnapshot() {
        let effect = IRAerochromeEffect()
        let snapshot = EditSnapshot(
            irAerochromeEnabled: true,
            irAerochrome: 0.65,
            irAerochromeFoliageStrength: 1.2,
            irAerochromeSkyStrength: 0.4,
            irAerochromeSkinStrength: 0.3,
            irAerochromeFoliageDetectThreshold: 0.5
        )

        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.65)
        #expect(params.foliageStrength == 1.2)
        #expect(params.skyStrength == 0.4)
        #expect(params.skinStrength == 0.3)
        #expect(params.foliageDetectThreshold == 0.5)
    }

    @Test("Default snapshot strengths match the documented Aerochrome look")
    func defaultStrengthsMatchSpec() {
        // The consolidation step is expected to install these defaults
        // on `EditSnapshot.init`. Pinning them here so a future drift
        // in defaults can't silently alter the canonical look.
        let snapshot = EditSnapshot(irAerochromeEnabled: true, irAerochrome: 1.0)
        let params = IRAerochromeEffect().makeParameters(for: snapshot)

        #expect(params.foliageStrength == 1.0)
        #expect(params.skyStrength == 0.7)
        #expect(params.skinStrength == 0.5)
        #expect(params.foliageDetectThreshold == 0.3)
    }

    // MARK: - Name + kernel

    @Test("Effect name is human-readable and stable for logging")
    func effectName() {
        #expect(IRAerochromeEffect().name == "IR Aerochrome")
    }

    @Test("Kernel name matches the Metal function symbol")
    func kernelName() {
        // The `ir_aerochrome` symbol is the kernel-function name in
        // `IRAerochrome.metal`. Pinned because the
        // `SinglePassEffect.apply` default looks up the pipeline state
        // by this string at dispatch time — a rename on either side
        // without the other would fail at runtime, not compile time.
        #expect(IRAerochromeEffect().kernelName == "ir_aerochrome")
    }

    // MARK: - Layout
    //
    // `IRAerochromeParams` is bound via `MTLComputeCommandEncoder.setBytes`
    // which is a raw memcpy of the struct contents. Layout drift between
    // the Swift struct and the Metal `struct IRAerochromeParams` would
    // silently corrupt the kernel inputs (e.g. `skyStrength` reading
    // `skinStrength`'s bits) — these tests pin the contract.

    @Test("Params struct has the expected 20-byte stride (5× Float, no padding)")
    func paramsStride() {
        // Five Float fields × 4 bytes each, natural 4-byte alignment,
        // no padding — must equal 20 bytes for the Metal `setBytes`
        // memcpy to match the kernel's `IRAerochromeParams` layout.
        #expect(MemoryLayout<IRAerochromeParams>.stride == 20)
    }

    @Test("Params struct has 4-byte alignment (matches Metal float alignment)")
    func paramsAlignment() {
        #expect(MemoryLayout<IRAerochromeParams>.alignment == 4)
    }

    @Test("Params struct size matches stride (no trailing padding)")
    func paramsSizeMatchesStride() {
        // For a BitwiseCopyable struct of homogeneous 4-byte Floats,
        // size and stride must coincide. A divergence would indicate
        // the compiler inserted padding the Metal struct doesn't.
        #expect(
            MemoryLayout<IRAerochromeParams>.size
                == MemoryLayout<IRAerochromeParams>.stride)
    }
}
