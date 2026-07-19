import Foundation
import Testing

@testable import Luce

@Suite("RAW native white balance")
struct RAWWhiteBalanceModelTests {
    /// Anti-regression anchor: recomposing the working matrix for the *original*
    /// as-shot neutral must reproduce the parsed `cameraToWorkingRGB` byte-for-byte, so
    /// leaving the controls at as-shot never perturbs a rendered pixel.
    @Test func recomposingAtTheAsShotNeutralReproducesTheParsedMatrixByteForByte() throws {
        // XYZ (D50 PCS) -> camera; a representative, clearly non-diagonal ColorMatrix1.
        let colorMatrix1: [Float] = [
            3.2406, -1.5372, -0.4986,
            -0.9689, 1.8758, 0.0415,
            0.0557, -0.2040, 1.0570,
        ]
        // Non-identity so `cameraToReference != identity` is exercised by the anchor.
        let cameraCalibration: [Float] = [
            1.1, 0, 0,
            0, 1, 0,
            0, 0, 0.9,
        ]
        // Camera reference RGB -> XYZ D50; arbitrary finite ForwardMatrix1.
        let forwardMatrix: [Float] = [
            0.7100, 0.1400, 0.1142,
            0.2700, 0.6800, 0.0500,
            0.0200, 0.1000, 0.7049,
        ]
        let asShotNeutral: [Float] = [0.62, 1.0, 0.79]

        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.floatEntry(tag: 50_721, values: colorMatrix1),
            DNGTestFixture.floatEntry(tag: 50_723, values: cameraCalibration),
            DNGTestFixture.floatEntry(tag: 50_728, values: asShotNeutral),
            DNGTestFixture.floatEntry(tag: 50_964, values: forwardMatrix),
        ])

        let image = try DNGParser.parse(data)
        let model = try #require(image.whiteBalanceModel)

        let recomputed = try model.cameraToWorking(forTargetNeutral: model.asShotNeutral)

        // Byte-exact (the hard requirement) — and therefore trivially within 1e-5.
        #expect(recomputed == image.cameraToWorkingRGB)
        for (recomputedValue, parsedValue) in zip(
            Self.values(of: recomputed),
            Self.values(of: image.cameraToWorkingRGB)
        ) {
            #expect(abs(recomputedValue - parsedValue) < 1e-5)
        }
    }

    /// Kim et al. 2002 maps 6504 K to the D65 x within tolerance and 3200 K to a warmer
    /// (larger x) chromaticity.
    ///
    /// Note: these polynomials trace the *Planckian* locus. At 6504 K y ≈ 0.3236, which
    /// is ~0.005 below D65's off-locus 0.3290; the assertion targets the locus value the
    /// formula actually produces (see the task report's deviations).
    @Test func cctToChromaticityTracksThePlanckianLocus() {
        let d65 = RAWWhiteBalanceModel.cctToXY(temperatureK: 6504, tint: 0)
        #expect(abs(d65.x - 0.3128) < 0.003)
        #expect(abs(d65.y - 0.3236) < 0.003)

        let warm = RAWWhiteBalanceModel.cctToXY(temperatureK: 3200, tint: 0)
        #expect(warm.x > d65.x)

        // tint == 0 must be the exact locus point (no perpendicular offset).
        let onLocus = RAWWhiteBalanceModel.cctToXY(temperatureK: 5000, tint: 0)
        let greenShift = RAWWhiteBalanceModel.cctToXY(temperatureK: 5000, tint: 120)
        let magentaShift = RAWWhiteBalanceModel.cctToXY(temperatureK: 5000, tint: -120)
        #expect(greenShift.y > onLocus.y)
        #expect(magentaShift.y < onLocus.y)
    }

    /// A lower-than-as-shot target temperature increases the effective red channel gain
    /// (`1 / referenceNeutral.r`) — the sign the identity-anchored relative gain produces.
    @Test func lowerThanAsShotTemperatureIncreasesRedGain() throws {
        let colorMatrix = try RAWMatrix3x3(values: [
            3.2406, -1.5372, -0.4986,
            -0.9689, 1.8758, 0.0415,
            0.0557, -0.2040, 1.0570,
        ])
        // AnalogBalance and CameraCalibration are identity, so `cameraToReference` is
        // identity and the reference-space red gain is exactly `1 / targetNeutral.r`.
        let model = RAWWhiteBalanceModel(
            asShotNeutral: SIMD3(0.9, 1.0, 0.8),
            colorMatrix: colorMatrix,
            asShotTemperatureK: 5000,
            asShotTint: 0,
            configuration: .single(forward: .identity, cameraToReference: .identity)
        )

        let asShotCamera = model.cameraNeutral(
            temperatureK: model.asShotTemperatureK,
            tint: model.asShotTint
        )
        let coolerTargetCamera = model.cameraNeutral(temperatureK: 3200, tint: 0)

        // A warmer illuminant drives a higher camera red-to-green response.
        #expect(coolerTargetCamera.x / coolerTargetCamera.y > asShotCamera.x / asShotCamera.y)

        // Identity-anchored relative gain, mirroring `MetalRAWEngine`.
        let ratio = asShotCamera / coolerTargetCamera
        let targetNeutral = model.asShotNeutral * ratio

        let asShotRedGain = 1 / model.asShotNeutral.x
        let targetRedGain = 1 / targetNeutral.x
        #expect(targetRedGain > asShotRedGain)

        // The recomposed matrix stays finite/usable.
        let matrix = try model.cameraToWorking(forTargetNeutral: targetNeutral)
        #expect(matrix.isFinite)
    }

    // MARK: - Dual-illuminant

    /// A representative dual-illuminant calibration (5000 K / 6500 K endpoints, diagonal
    /// ColorMatrix/CameraCalibration pair, non-diagonal ForwardMatrix2) whose AsShotNeutral
    /// lands at an intermediate white, so parsing exercises the iterative white solve and
    /// reciprocal-temperature interpolation rather than an endpoint short-circuit.
    private nonisolated static func dualIlluminantFixture() -> Data {
        DNGTestFixture.linearRaw(
            extraEntries: DNGTestFixture.dualCalibrationEntries(
                asShotNeutral: [0.975_227_95, 1, 0.958_627_5],
                colorMatrix1: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                colorMatrix2: [1 / 1.2, 0, 0, 0, 1 / 0.8, 0, 0, 0, 1 / 1.1],
                cameraCalibration1: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                cameraCalibration2: [1.2, 0, 0, 0, 0.8, 0, 0, 0, 1.1],
                forwardMatrix1: [0.9642, 0, 0, 0, 1, 0, 0, 0, 0.8249],
                forwardMatrix2: [0.75, 0.2, 0.0142, 0.1, 0.8, 0.1, 0.0249, 0.1, 0.7],
                calibrationIlluminant1: 23,
                calibrationIlluminant2: 21
            ))
    }

    /// Dual analogue of the single anchor: a dual-illuminant file now builds a model too,
    /// and recomposing its working matrix at the original as-shot neutral must reproduce the
    /// parsed `cameraToWorkingRGB` byte-for-byte. The parse-time transforms and the model
    /// recompute share `DNGParser.dualCameraToXYZD50`, so the iterative solve runs on
    /// bit-identical input both times — true reproduction, not a stored-matrix short-circuit.
    @Test func recomposingAtTheAsShotNeutralReproducesTheDualMatrixByteForByte() throws {
        let image = try DNGParser.parse(Self.dualIlluminantFixture())
        let model = try #require(image.whiteBalanceModel)

        let recomputed = try model.cameraToWorking(forTargetNeutral: model.asShotNeutral)

        // Byte-exact (the hard requirement) — and therefore trivially within 1e-5.
        #expect(recomputed == image.cameraToWorkingRGB)
        for (recomputedValue, parsedValue) in zip(
            Self.values(of: recomputed),
            Self.values(of: image.cameraToWorkingRGB)
        ) {
            #expect(abs(recomputedValue - parsedValue) < 1e-5)
        }
    }

    /// A lower-than-as-shot target temperature increases the effective red channel gain for
    /// a dual-illuminant model too — the sign the identity-anchored relative gain produces.
    @Test func lowerThanAsShotTemperatureIncreasesRedGainForDualIlluminant() throws {
        let image = try DNGParser.parse(Self.dualIlluminantFixture())
        let model = try #require(image.whiteBalanceModel)

        let asShotCamera = model.cameraNeutral(
            temperatureK: model.asShotTemperatureK,
            tint: model.asShotTint
        )
        let coolerTargetCamera = model.cameraNeutral(
            temperatureK: model.asShotTemperatureK - 1_500,
            tint: 0
        )

        // A warmer illuminant drives a higher camera red-to-green response.
        #expect(coolerTargetCamera.x / coolerTargetCamera.y > asShotCamera.x / asShotCamera.y)

        // Identity-anchored relative gain, mirroring `MetalRAWEngine.resolvedCameraToWorking`.
        let ratio = asShotCamera / coolerTargetCamera
        let targetNeutral = model.asShotNeutral * ratio

        let asShotRedGain = 1 / model.asShotNeutral.x
        let targetRedGain = 1 / targetNeutral.x
        #expect(targetRedGain > asShotRedGain)

        // The recomposed dual matrix stays finite/usable.
        let matrix = try model.cameraToWorking(forTargetNeutral: targetNeutral)
        #expect(matrix.isFinite)
    }

    private nonisolated static func values(of matrix: RAWMatrix3x3) -> [Float] {
        [
            matrix.m00, matrix.m01, matrix.m02,
            matrix.m10, matrix.m11, matrix.m12,
            matrix.m20, matrix.m21, matrix.m22,
        ]
    }
}
