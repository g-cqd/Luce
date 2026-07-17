import Dependence
import Foundation
@preconcurrency import Metal
import Testing
import simd

@testable import Luce

@Suite("Frames module")
struct FramesTests {
    // MARK: - PolaroidBorderFrame.isActive

    @Test func polaroidInactiveAtIdentity() {
        let frame = PolaroidBorderFrame()
        #expect(!frame.isActive(for: .identity))
    }

    @Test func polaroidInactiveWhenDisabled() {
        let frame = PolaroidBorderFrame()
        #expect(
            !frame.isActive(
                for: EditSnapshot(
                    polaroidBorderEnabled: false,
                    polaroidBorderAgedness: 0.5
                )
            )
        )
    }

    @Test func polaroidActiveWhenEnabled() {
        let frame = PolaroidBorderFrame()
        #expect(
            frame.isActive(
                for: EditSnapshot(
                    polaroidBorderEnabled: true,
                    polaroidBorderAgedness: 0.2
                )
            )
        )
    }

    // MARK: - PolaroidBorderFrame.makeParameters

    @Test func polaroidParametersMapAgednessFromSnapshot() {
        let frame = PolaroidBorderFrame()
        let snapshot = EditSnapshot(
            polaroidBorderEnabled: true,
            polaroidBorderAgedness: 0.42
        )
        let params = frame.makeParameters(for: snapshot)

        #expect(params.agedness == 0.42)
    }

    @Test func polaroidParametersClampAgednessToUnitInterval() {
        let frame = PolaroidBorderFrame()

        // Below 0 clamps to 0.
        let low = frame.makeParameters(
            for: EditSnapshot(polaroidBorderEnabled: true, polaroidBorderAgedness: -0.5)
        )
        #expect(low.agedness == 0)

        // Above 1 clamps to 1.
        let high = frame.makeParameters(
            for: EditSnapshot(polaroidBorderEnabled: true, polaroidBorderAgedness: 1.7)
        )
        #expect(high.agedness == 1.0)
    }

    @Test func polaroidParametersUseGeometricConstants() {
        let frame = PolaroidBorderFrame()
        let params = frame.makeParameters(
            for: EditSnapshot(polaroidBorderEnabled: true)
        )

        #expect(params.leftInset == PolaroidBorderFrame.leftInset)
        #expect(params.rightInset == PolaroidBorderFrame.rightInset)
        #expect(params.topInset == PolaroidBorderFrame.topInset)
        #expect(params.bottomInset == PolaroidBorderFrame.bottomInset)
    }

    @Test func polaroidBaseColorIsAgedOffWhite() {
        // Locks the cream-paper RGB so a careless edit can't silently
        // shift the visual identity of the frame.
        let frame = PolaroidBorderFrame()
        let params = frame.makeParameters(for: EditSnapshot(polaroidBorderEnabled: true))

        #expect(params.baseColor.x == 0.95)
        #expect(params.baseColor.y == 0.94)
        #expect(params.baseColor.z == 0.91)
    }

    // MARK: - PolaroidBorderFrame.aspectMultiplier

    @Test func polaroidAspectMultiplierMatchesSX70Spec() {
        // SX-70: 3.483" wide / 3.108" image, 4.233" tall / 3.024" image.
        // Width  multiplier ≈ 1.122
        // Height multiplier ≈ 1.412
        let frame = PolaroidBorderFrame()
        let multiplier = frame.aspectMultiplier(for: .identity)

        #expect(multiplier.x == 1.122)
        #expect(multiplier.y == 1.412)
    }

    @Test func polaroidAspectMultiplierIsIndependentOfSnapshot() {
        // Border geometry is fixed by the SX-70 physical spec — it
        // never varies with the agedness slider or any other field.
        let frame = PolaroidBorderFrame()
        let identityMul = frame.aspectMultiplier(for: .identity)
        let agedMul = frame.aspectMultiplier(
            for: EditSnapshot(polaroidBorderEnabled: true, polaroidBorderAgedness: 0.9)
        )

        #expect(identityMul == agedMul)
    }

    // MARK: - PolaroidBorderFrame.apply (size)

    @Test func polaroidApplyProducesExpectedSize() throws {
        @Dependency(\.metalContext) var metal
        let frame = PolaroidBorderFrame()

        let inputW = 1000
        let inputH = 800
        let input = try metal.makeTexture(width: inputW, height: inputH)
        let snapshot = EditSnapshot(polaroidBorderEnabled: true)

        let output = try runFrame(frame, on: input, snapshot: snapshot, metal: metal)

        // ceil(1000 × 1.122) = 1122, ceil(800 × 1.412) = 1130
        #expect(output.width == Int((Float(inputW) * 1.122).rounded(.up)))
        #expect(output.height == Int((Float(inputH) * 1.412).rounded(.up)))
    }

    // MARK: - SprocketHoleFrame.isActive

    @Test func sprocketInactiveAtIdentity() {
        let frame = SprocketHoleFrame()
        #expect(!frame.isActive(for: .identity))
    }

    @Test func sprocketInactiveWhenDisabled() {
        let frame = SprocketHoleFrame()
        #expect(
            !frame.isActive(
                for: EditSnapshot(
                    sprocketHoleEnabled: false,
                    sprocketHoleIntensity: 0.8
                )
            )
        )
    }

    @Test func sprocketActiveWhenEnabled() {
        let frame = SprocketHoleFrame()
        #expect(
            frame.isActive(
                for: EditSnapshot(
                    sprocketHoleEnabled: true,
                    sprocketHoleIntensity: 0.5
                )
            )
        )
    }

    // MARK: - SprocketHoleFrame.makeParameters

    @Test func sprocketParametersMapIntensityFromSnapshot() {
        let frame = SprocketHoleFrame()
        let params = frame.makeParameters(
            for: EditSnapshot(
                sprocketHoleEnabled: true,
                sprocketHoleIntensity: 0.7
            )
        )

        #expect(params.intensity == 0.7)
    }

    @Test func sprocketParametersClampIntensityToUnitInterval() {
        let frame = SprocketHoleFrame()

        let low = frame.makeParameters(
            for: EditSnapshot(sprocketHoleEnabled: true, sprocketHoleIntensity: -0.5)
        )
        #expect(low.intensity == 0)

        let high = frame.makeParameters(
            for: EditSnapshot(sprocketHoleEnabled: true, sprocketHoleIntensity: 1.4)
        )
        #expect(high.intensity == 1.0)
    }

    @Test func sprocketParametersUseGeometricConstants() {
        let frame = SprocketHoleFrame()
        let params = frame.makeParameters(
            for: EditSnapshot(sprocketHoleEnabled: true)
        )

        #expect(params.bandFraction == SprocketHoleFrame.bandFraction)
        #expect(params.holeHeight == SprocketHoleFrame.holeHeight)
        #expect(params.holeWidth == SprocketHoleFrame.holeWidth)
        #expect(params.holeSpacing == SprocketHoleFrame.holeSpacing)
        #expect(params.cornerRadius == SprocketHoleFrame.cornerRadius)
    }

    // MARK: - SprocketHoleFrame.aspectMultiplier

    @Test func sprocketAspectMultiplierMatches35mmExtension() {
        // 35mm-style frame extension: width unchanged, height grows by
        // 4.16 % top and bottom = +8.32 % total.
        let frame = SprocketHoleFrame()
        let multiplier = frame.aspectMultiplier(for: .identity)

        #expect(multiplier.x == 1.0)
        #expect(multiplier.y == 1.083)
    }

    // MARK: - SprocketHoleFrame.apply (size)

    @Test func sprocketApplyProducesExpectedSize() throws {
        @Dependency(\.metalContext) var metal
        let frame = SprocketHoleFrame()

        let inputW = 1200
        let inputH = 800
        let input = try metal.makeTexture(width: inputW, height: inputH)
        let snapshot = EditSnapshot(
            sprocketHoleEnabled: true,
            sprocketHoleIntensity: 0.5
        )

        let output = try runFrame(frame, on: input, snapshot: snapshot, metal: metal)

        // Width unchanged, height grows by 1.083 ×
        #expect(output.width == inputW)
        #expect(output.height == Int((Float(inputH) * 1.083).rounded(.up)))
    }

    // MARK: - AnyFrame Type Erasure

    @Test func anyFrameForwardsIsActiveAndAspectAndName() {
        let polaroid = PolaroidBorderFrame()
        let wrapped = AnyFrame(polaroid)

        let off = EditSnapshot.identity
        let on = EditSnapshot(polaroidBorderEnabled: true)

        #expect(wrapped.name == "Polaroid Border")
        #expect(wrapped.isActive(for: off) == polaroid.isActive(for: off))
        #expect(wrapped.isActive(for: on) == polaroid.isActive(for: on))
        #expect(wrapped.aspectMultiplier(for: on) == polaroid.aspectMultiplier(for: on))
    }

    // MARK: - Params Layout Sanity

    @Test func polaroidParamsAreBitwiseCopyable() {
        let value = PolaroidBorderParams(
            leftInset: 0.054,
            rightInset: 0.054,
            topInset: 0.025,
            bottomInset: 0.260,
            baseColor: SIMD3<Float>(0.95, 0.94, 0.91),
            agedColor: SIMD3<Float>(0.86, 0.78, 0.62),
            agedness: 0.2
        )
        requireBitwiseCopyable(value)
    }

    @Test func sprocketParamsAreBitwiseCopyable() {
        let value = SprocketHoleParams(
            bandFraction: 0.0416,
            holeHeight: 0.033,
            holeWidth: 0.0132,
            holeSpacing: 0.024,
            cornerRadius: 0.15,
            intensity: 0.5,
            filmBaseColor: SIMD3<Float>(0.04, 0.035, 0.03)
        )
        requireBitwiseCopyable(value)
    }

    // MARK: - Name strings

    @Test func polaroidFrameName() {
        #expect(PolaroidBorderFrame().name == "Polaroid Border")
    }

    @Test func sprocketFrameName() {
        #expect(SprocketHoleFrame().name == "Sprocket Holes")
    }

    // MARK: - Helpers

    /// Builds a fresh `EffectContext` for `input`, runs `frame.apply`,
    /// commits the command buffer, and returns the resulting texture.
    /// The output texture is sized larger than `input` so it is **not**
    /// heap-backed — the allocator passed in is only there to satisfy
    /// `EffectContext`'s required field.
    private func runFrame<F: Frame>(
        _ frame: F,
        on input: MTLTexture,
        snapshot: EditSnapshot,
        metal: MetalContext
    ) throws -> MTLTexture {
        let commandBuffer = try metal.makeCommandBuffer()
        let allocator = HeapTextureAllocator(
            metal: metal,
            heap: metal.makeHeap(width: input.width, height: input.height, capacity: 2),
            width: input.width,
            height: input.height
        )
        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: input.width,
            height: input.height,
            imageDiagonal: sqrtf(Float(input.width * input.width + input.height * input.height)),
            allocator: allocator,
            depthData: nil
        )

        let output = try frame.apply(input: input, snapshot: snapshot, context: context)
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        return output
    }

    private func requireBitwiseCopyable<T: BitwiseCopyable>(_: T) {}
}
