import Foundation
import Metal
import Testing

@testable import Luce

/// Validates the RAW color-accuracy machinery on known-answer cases.
///
/// Two lanes: the published CIEDE2000 test vectors (Sharma, Wu, Dalal 2005) pin the ΔE math to the
/// reference implementation, and a small synthetic DNG confirms the native Metal develop agrees with
/// a deterministic CPU reference (`cameraToWorkingRGB · cameraRGB`) to a negligible ΔE. Together they
/// prove the ΔE-from-native-develop pipeline works end to end, ready for a future ColorChecker corpus.
@Suite("RAW accuracy harness")
struct RAWAccuracyHarnessTests {
    /// One row of the CIEDE2000 reference test data.
    nonisolated struct SharmaVector: Sendable, CustomTestStringConvertible {
        let reference: RAWAccuracyHarness.Lab
        let sample: RAWAccuracyHarness.Lab
        let expected: Double

        nonisolated init(
            _ l1: Double, _ a1: Double, _ b1: Double,
            _ l2: Double, _ a2: Double, _ b2: Double,
            _ expected: Double
        ) {
            reference = RAWAccuracyHarness.Lab(l: l1, a: a1, b: b1)
            sample = RAWAccuracyHarness.Lab(l: l2, a: a2, b: b2)
            self.expected = expected
        }

        nonisolated var testDescription: String {
            "(\(reference.l),\(reference.a),\(reference.b))→(\(sample.l),\(sample.a),\(sample.b))=\(expected)"
        }
    }

    /// A representative spread of the 34-row Sharma reference set, covering hue wrap-around, near-zero
    /// chroma, the blue-hue rotation term, neutral pairs, and real-color pairs.
    private nonisolated static let sharmaVectors: [SharmaVector] = [
        SharmaVector(50, 2.6772, -79.7751, 50, 0, -82.7485, 2.0425),
        SharmaVector(50, 3.1571, -77.2803, 50, 0, -82.7485, 2.8615),
        SharmaVector(50, 2.8361, -74.0200, 50, 0, -82.7485, 3.4412),
        SharmaVector(50, -1.3802, -84.2814, 50, 0, -82.7485, 1.0000),
        SharmaVector(50, 0, 0, 50, -1, 2, 2.3669),
        SharmaVector(50, -1, 2, 50, 0, 0, 2.3669),
        SharmaVector(50, 2.4900, -0.0010, 50, -2.4900, 0.0009, 7.1792),
        SharmaVector(50, 2.4900, -0.0010, 50, -2.4900, 0.0011, 7.2195),
        SharmaVector(50, -0.0010, 2.4900, 50, 0.0009, -2.4900, 4.8045),
        SharmaVector(50, -0.0010, 2.4900, 50, 0.0011, -2.4900, 4.7461),
        SharmaVector(50, 2.5000, 0, 50, 0, -2.5000, 4.3065),
        SharmaVector(50, 2.5000, 0, 73, 25, -18, 27.1492),
        SharmaVector(50, 2.5000, 0, 61, -5, 29, 22.8977),
        SharmaVector(50, 2.5000, 0, 56, -27, -3, 31.9030),
        SharmaVector(50, 2.5000, 0, 58, 24, 15, 19.4535),
        SharmaVector(60.2574, -34.0099, 36.2677, 60.4626, -34.1751, 39.4387, 1.2644),
        SharmaVector(63.0109, -31.0961, -5.8663, 62.8187, -29.7946, -4.0864, 1.2630),
        SharmaVector(35.0831, -44.1164, 3.7933, 35.0232, -40.0716, 1.5901, 1.8645),
        SharmaVector(22.7233, 20.0904, -46.6940, 23.0331, 14.9730, -42.5619, 2.0373),
        SharmaVector(90.8027, -2.0831, 1.4410, 91.1528, -1.6435, 0.0447, 1.4441),
        SharmaVector(6.7747, -0.2908, -2.4247, 5.8714, -0.0985, -2.2286, 0.6377),
        SharmaVector(2.0776, 0.0795, -1.1350, 0.9033, -0.0636, -0.5514, 0.9082),
    ]

    @Test(arguments: sharmaVectors)
    func matchesPublishedCIEDE2000Vectors(_ vector: SharmaVector) {
        let computed = RAWAccuracyHarness.deltaE2000(vector.reference, vector.sample)
        #expect(
            abs(computed - vector.expected) < 1e-4,
            "ΔE2000 \(computed) differs from reference \(vector.expected)"
        )
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func nativeDevelopMatchesCPUReferenceOnSyntheticDNG() async throws {
        let data = DNGTestFixture.linearRaw()
        let image = try DNGParser.parse(data)
        try #require(image.samples.count >= 3)
        try #require(image.blackLevels.count >= 3)
        try #require(image.blackNormalizationRanges.count >= 3)

        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(data)
        let fullResolution = try await engine.renderFullResolution(asset, tileSize: 64)
        let gpuPixel = try #require(Self.firstPixel(of: fullResolution))

        // Deterministic CPU reference: a plain LinearRaw fixture has no gain map or tone curve, so
        // develop reduces to the camera-to-working color transform of the black-normalized sample.
        let cameraRGB = (
            (Float(image.samples[0]) - image.blackLevels[0]) / image.blackNormalizationRanges[0],
            (Float(image.samples[1]) - image.blackLevels[1]) / image.blackNormalizationRanges[1],
            (Float(image.samples[2]) - image.blackLevels[2]) / image.blackNormalizationRanges[2]
        )
        let reference = image.cameraToWorkingRGB.applying(to: cameraRGB)

        let gpuLab = RAWAccuracyHarness.labFromLinearDisplayP3(
            SIMD3(Double(gpuPixel[0]), Double(gpuPixel[1]), Double(gpuPixel[2])))
        let cpuLab = RAWAccuracyHarness.labFromLinearDisplayP3(
            SIMD3(Double(reference.0), Double(reference.1), Double(reference.2)))
        let deltaE = RAWAccuracyHarness.deltaE2000(cpuLab, gpuLab)

        CorpusReporter.line(
            "[RAW-ACCURACY] synthetic linearRaw develop vs CPU reference: deltaE2000=\(deltaE) "
                + "gpu=(\(gpuPixel[0]),\(gpuPixel[1]),\(gpuPixel[2])) "
                + "cpu=(\(reference.0),\(reference.1),\(reference.2))"
        )
        #expect(
            deltaE < 2.0,
            "native develop should match the CPU reference within a small ΔE (was \(deltaE))"
        )
    }

    /// Reads the RGBA pixel carrying stored sensor pixel (0, 0) via a one-pixel blit.
    ///
    /// The develop kernel writes bottom-up so the texture reads upright through
    /// `CIImage(mtlTexture:)` (the `MetalContext.makeCIImage` bridge, whose vertical
    /// convention matches `CIContext.render`): stored sensor row 0 lands on texture
    /// row `height - 1`. This accuracy oracle compares the develop of sensor (0, 0)
    /// against a CPU reference, so it reads there — the develop math is unchanged;
    /// only the texture row is corrected by the orientation-convention fix.
    private nonisolated static func firstPixel(of texture: MTLTexture) -> [Float]? {
        let bytesPerRow = 256
        guard
            let buffer = texture.device.makeBuffer(
                length: bytesPerRow, options: .storageModeShared),
            let queue = texture.device.makeCommandQueue(),
            let commandBuffer = queue.makeCommandBuffer(),
            let blit = commandBuffer.makeBlitCommandEncoder()
        else { return nil }

        blit.copy(
            from: texture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: texture.height - 1, z: 0),
            sourceSize: MTLSize(width: 1, height: 1, depth: 1),
            to: buffer,
            destinationOffset: 0,
            destinationBytesPerRow: bytesPerRow,
            destinationBytesPerImage: bytesPerRow
        )
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else { return nil }

        let words = buffer.contents().bindMemory(to: UInt16.self, capacity: 4)
        return (0..<4).map { Float(Float16(bitPattern: words[$0])) }
    }
}
