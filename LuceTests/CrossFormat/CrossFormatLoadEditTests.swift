import CoreImage
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Luce

/// P0 — cross-format load-and-edit smoke (the biggest coverage hole the audit
/// found: nothing decoded a real JPEG/TIFF/HEIC/RAW/ProRAW and edited it).
///
/// For every format the test decodes real container bytes through the app's
/// real load chokepoint (`ImageDocument.makeLoadPayload`), then pushes the
/// decoded pixels through the real `ImagePipeline` effect chain with a
/// representative multi-effect edit, and asserts the output is finite,
/// correctly-sized, and non-degenerate. One parameterized table = the matrix.
@Suite("Cross-format load-and-edit smoke")
struct CrossFormatLoadEditTests {
    /// One row of the format × effect matrix.
    enum Sample: String, CaseIterable, CustomTestStringConvertible {
        case jpeg, png, tiff, heic
        case syntheticDNG
        case corpusRAW

        var testDescription: String { rawValue }

        /// May be legitimately absent on a given host: HEIC needs an HEVC
        /// encoder (missing on some simulators); the corpus is git-ignored and
        /// may not be fetched. Availability is reported by
        /// `CrossFormatAvailabilityTests`.
        var isOptional: Bool { self == .heic || self == .corpusRAW }

        /// RAW containers retain their bytes for re-decode; standard formats do not.
        var expectsRAWData: Bool { self == .syntheticDNG || self == .corpusRAW }

        /// The synthetic DNG is hand-built for the app's own native RAW engine
        /// (`DNGParser` / `MetalRAWEngine`), which Apple's `CIRAWFilter` rejects,
        /// so it only loads through the native strict-mode path
        /// (`forceNativeRAWEngine: true`) — a real, shipping load path used when
        /// `AppSettings.forceNativeRAWEngine` is on. The corpus DNG decodes via
        /// the default (CIRAWFilter) path.
        var forceNativeRAWEngine: Bool { self == .syntheticDNG }

        /// Native strict-mode returns a prepared sensor source.
        var expectsNativeRAWSource: Bool { self == .syntheticDNG }

        /// Whether the payload's preview surface carries real decoded pixels.
        /// For the native-RAW path the preview is a deliberate placeholder
        /// (`CIImage(color:)` — the real canvas render installs later via
        /// `installNativePreviewTexture`, out of scope for this suite), so only
        /// the finite + correctly-sized guarantees apply to that row. Real RAW
        /// pixel non-degeneracy is proven by the corpus row.
        var producesRealPreviewPixels: Bool { self != .syntheticDNG }

        /// Container bytes, or `nil` when the format is unavailable on this host.
        func data() -> Data? {
            switch self {
                case .jpeg: return CrossFormatFixtures.encoded(as: .jpeg)
                case .png: return CrossFormatFixtures.encoded(as: .png)
                case .tiff: return CrossFormatFixtures.encoded(as: .tiff)
                case .heic: return CrossFormatFixtures.encoded(as: .heic)
                case .syntheticDNG: return DNGTestFixture.linearRaw()
                case .corpusRAW: return CrossFormatCorpus.proRAWData()
            }
        }
    }

    @Test(arguments: Sample.allCases)
    func loadsAndAppliesMultiEffectEdit(_ sample: Sample) async throws {
        guard let data = sample.data() else {
            // Unavailable on this host (optional formats only). A missing
            // required fixture is a real failure.
            if !sample.isOptional {
                Issue.record("Required fixture for \(sample) could not be produced")
            }
            return
        }

        // 1. Decode through the REAL load path.
        let payload = try #require(
            ImageDocument.makeLoadPayload(
                from: data, forceNativeRAWEngine: sample.forceNativeRAWEngine
            ),
            "makeLoadPayload returned nil for \(sample)"
        )

        #expect(payload.pixelWidth > 0)
        #expect(payload.pixelHeight > 0)
        #expect(payload.originalImage.extent.width > 0)
        #expect(payload.originalImage.extent.height > 0)
        #expect(payload.previewImage.extent.width > 0)
        #expect(payload.previewImage.extent.height > 0)

        // RAW-vs-standard load contract.
        if sample.expectsRAWData {
            #expect(payload.rawData != nil, "\(sample) is RAW → rawData retained for redecode")
        } else {
            #expect(payload.rawData == nil, "\(sample) is non-RAW → no rawData")
            #expect(payload.isProRAW == false, "\(sample) is non-RAW → not ProRAW")
            #expect(payload.supportsDepth == false, "\(sample) synthetic source carries no depth")
        }
        if sample.expectsNativeRAWSource {
            #expect(payload.nativeRAWSource != nil, "\(sample) loaded via the native RAW engine")
        }

        // 2. Apply a representative multi-effect edit through the REAL chain.
        let input = CrossFormatEdit.editInput(from: payload.previewImage)
        let pipeline = ImagePipeline()
        let output = try await pipeline.process(
            image: input, snapshot: CrossFormatEdit.multiEffect
        )

        // 3a. Correctly-sized — the effect chain preserves extent.
        #expect(
            Int(output.extent.width) == Int(input.extent.width),
            "\(sample) output width \(output.extent.width) != input \(input.extent.width)"
        )
        #expect(
            Int(output.extent.height) == Int(input.extent.height),
            "\(sample) output height \(output.extent.height) != input \(input.extent.height)"
        )

        // 3b. Finite (all rows), and non-degenerate for real-pixel decodes
        // (not all-black, not flat/NaN).
        let stats = CrossFormatEdit.stats(of: output)
        #expect(stats.allFinite, "\(sample) produced non-finite pixels")
        if sample.producesRealPreviewPixels {
            #expect(stats.maxComponent > 0.001, "\(sample) produced an all-black frame")
            #expect(stats.range > 0.001, "\(sample) produced a flat/degenerate frame")
        }
    }

    // MARK: - R2: HDR-HEIC preview/export divergence pin

    /// Pins the deliberate R2 divergence (documented in
    /// `ImageDocument.makeLoadPayload`): `originalImage` is the full-resolution
    /// `.expandToHDR` recipe that feeds BOTH export (`ExportSheetContent` builds
    /// the request from `document.originalImage`) and the HQ zoom overlay
    /// (`EditorPresenter.updateHQViewport` renders `document.originalImage`), so
    /// what the user inspects at zoom already matches the exported file. The
    /// interactive `previewImage` is the memory-bounded SDR thumbnail.
    ///
    /// This catches the two regressions the divergence guards against: pointing
    /// the preview at `originalImage` (reintroduces the 48 MP-HEIC OOM), or
    /// downscaling / dropping `.expandToHDR` from `originalImage` (silently
    /// exports HDR HEIC as low-res / SDR).
    @Test func exportRecipeIsFullResolutionAndDistinctFromPreview() throws {
        let data = try #require(CrossFormatFixtures.encoded(as: .jpeg))
        let payload = try #require(ImageDocument.makeLoadPayload(from: data))

        #expect(
            payload.originalImage !== payload.previewImage,
            "export/zoom recipe and fit-view preview must be distinct surfaces"
        )
        #expect(
            Int(payload.originalImage.extent.width) == payload.pixelWidth,
            "originalImage (export recipe) must stay full-resolution"
        )
        #expect(
            Int(payload.originalImage.extent.height) == payload.pixelHeight,
            "originalImage (export recipe) must stay full-resolution"
        )
    }

    /// Best-effort HDR pin: when this host can synthesise an HDR-gain-map HEIC,
    /// the HDR capability lights up and BOTH surfaces still load + edit to
    /// finite pixels (export/zoom from the `.expandToHDR` `originalImage`,
    /// fit-view from the SDR thumbnail — the R2 divergence). Skips cleanly when
    /// gain-map synthesis is unavailable; the deterministic pin above still
    /// covers the divergence.
    @Test func hdrGainMapSourceLightsHDRCapabilityAndStillEdits() async throws {
        guard let data = CrossFormatFixtures.hdrGainMapHEIC(),
            let payload = ImageDocument.makeLoadPayload(from: data),
            payload.metadata.hasHDRData
        else {
            return
        }

        // hasHDRData → supportsHDRAdjustments (see PhotoCapabilities).
        #expect(payload.metadata.hasHDRData == true)
        #expect(payload.originalImage !== payload.previewImage)

        let output = try await ImagePipeline().process(
            image: CrossFormatEdit.editInput(from: payload.originalImage),
            snapshot: CrossFormatEdit.multiEffect
        )
        let stats = CrossFormatEdit.stats(of: output)
        #expect(stats.allFinite)
        #expect(stats.maxComponent > 0.001)
    }
}

// MARK: - Corpus access

/// Locates the real corpus ProRAW/DNG through the shared `CorpusIndex`, which
/// resolves `LuceTests/Corpus` from `#filePath` (or `LUCE_CORPUS_DIR`). Absent
/// on a CI checkout that hasn't fetched the git-ignored corpus.
enum CrossFormatCorpus {
    static func proRAWData() -> Data? {
        let index = CorpusIndex.shared
        guard index.isPresent else { return nil }
        guard
            let file = index.files(format: "dng").first(where: {
                $0.name.contains("apple-iphone-xs")
            })
        else { return nil }
        return try? index.data(for: file)
    }
}
